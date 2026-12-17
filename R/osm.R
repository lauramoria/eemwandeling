# Step 02b: walking network and marked walking routes from OpenStreetMap.
#
# TOP10NL misses many small paths (field paths, Klompenpaden over farmyards,
# paths through parks). OpenStreetMap has them, so the routes are calculated
# over the OSM network. Each OSM way gets the same attributes the TOP10NL roads
# have (typeweg, hoofdverkeersgebruik, verhardingstype), so step 03 works on
# either network. Step 03c checks the result against the BGT.
#
# Download: when the files below are missing they are fetched from the
# Overpass API (no key needed). Delete them to fetch them again.
#   data/raw/osm/eem_osm_paden.json        all highways in the route corridor,
#                                          as Overpass `convert` output
#   data/raw/osm/eem_osm_wandelroutes.json hiking route relations (lwn/rwn/nwn), `out geom`
#
# Outputs: work/lagen.gpkg layers wegen_osm and wandelroutes
# Licence: OpenStreetMap contributors, ODbL.

osm_excluded <- c(
  "motorway", "motorway_link", "trunk", "trunk_link", "raceway", "services",
  "construction", "proposed", "platform"
)
osm_unpaved <- c(
  "unpaved", "dirt", "ground", "grass", "sand", "earth", "mud", "woodchips",
  "grass_paver", "pebblestone"
)
osm_half_paved <- c("gravel", "fine_gravel", "compacted", "shells")

#' Translate OSM tags to the TOP10NL road attributes
#'
#' @param highway,surface,tracktype,bicycle,foot OSM tag values (`""` or `NA` when absent).
#' @return A tibble with columns `typeweg`, `hoofdverkeersgebruik`, `verhardingstype`.
osm_classify <- function(highway, surface, tracktype, bicycle, foot) {
  hw <- coalesce(highway, "")
  s <- coalesce(surface, "")
  tt <- coalesce(tracktype, "")
  typeweg <- case_when(
    hw %in% c("primary", "primary_link", "secondary", "secondary_link") ~ "regionale weg",
    hw %in% c("tertiary", "tertiary_link", "unclassified", "road") ~ "lokale weg",
    hw %in% c("residential", "living_street", "service", "pedestrian") ~ "straat",
    .default = "overig"
  )
  gebruik <- case_when(
    hw == "cycleway" | (hw == "path" & bicycle %in% "designated" & !foot %in% "designated") ~ "fietsers, bromfietsers",
    hw %in% c("footway", "pedestrian", "steps", "path", "bridleway") ~ "voetgangers",
    hw == "busway" ~ "busverkeer",
    .default = "gemengd verkeer"
  )
  verharding <- case_when(
    s %in% osm_unpaved ~ "onverhard",
    s %in% osm_half_paved ~ "half verhard",
    nzchar(s) ~ "verhard",
    hw == "track" ~ if_else(tt == "grade1", "verhard", "onverhard"),
    hw %in% c("path", "bridleway") ~ "onverhard",
    .default = "verhard"
  )
  tibble(typeweg = typeweg, hoofdverkeersgebruik = gebruik, verhardingstype = verharding)
}

#' Area in which OSM paths are downloaded
#'
#' The lines from stop to stop of each route (route stops followed by the Eem
#' stops, `via = "ja"`), buffered by `cfg$osm_buffer_m`, plus 1.5 km around the
#' Eem-system waters near those lines (the routes are drawn to the water).
#'
#' @param cfg Settings from [eem_config()].
#' @return An sfc POLYGON/MULTIPOLYGON in RD New.
osm_area <- function(cfg) {
  st <- read_csv(file.path(cfg$data, "stopplaatsen.csv"), show_col_types = FALSE)
  chords <- map(names(cfg$routes), \(code) {
    s <- bind_rows(
      st |> filter(route == code) |> arrange(volgorde),
      st |> filter(route == "E") |> arrange(volgorde)
    ) |>
      filter(via == "ja")
    st_linestring(cbind(s$x_rd, s$y_rd))
  }) |>
    st_sfc(crs = cfg$crs)
  area <- st_union(st_buffer(chords, cfg$osm_buffer_m, nQuadSegs = 16))
  gp <- file.path(cfg$work, "lagen.gpkg")
  if (has_layer(gp, "eem_systeem_lijn")) {
    water <- c(
      st_geometry(read_layer(gp, "eem_systeem_lijn")),
      st_geometry(read_layer(gp, "eem_systeem_vlak"))
    )
    near <- st_intersection(st_union(water), st_union(st_buffer(chords, 2 * cfg$osm_buffer_m, nQuadSegs = 16)))
    area <- st_union(area, st_buffer(near, 1500, nQuadSegs = 16))
  }
  st_simplify(area, dTolerance = 100)
}

#' Run an Overpass query and save the response
#'
#' Writes to a temporary file first, so an interrupted download leaves no
#' half file behind.
#'
#' @param query Overpass QL.
#' @param path Output file.
#' @param cfg Settings from [eem_config()].
#' @return `path`, invisibly.
overpass_download <- function(query, path, cfg) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- str_c(path, ".part")
  on.exit(unlink(tmp), add = TRUE)
  req <- httr2::request(cfg$overpass) |>
    httr2::req_user_agent(cfg$user_agent) |>
    httr2::req_body_form(data = query) |>
    httr2::req_timeout(600)
  # Overpass is a shared free service: on a busy server or a dropped
  # connection, wait and try again (manual loop: works with every httr2 version)
  for (attempt in 1:5) {
    ok <- tryCatch(
      {
        httr2::req_perform(req, path = tmp)
        TRUE
      },
      error = \(e) {
        if (attempt == 5) stop(e)
        message(sprintf("  Overpass: %s; retry in %d s", conditionMessage(e), 20 * attempt))
        Sys.sleep(20 * attempt)
        FALSE
      }
    )
    if (ok) break
  }
  file.rename(tmp, path)
  invisible(path)
}

#' Download all OSM ways with a highway tag in an area, tile by tile
#'
#' Small tiles keep every Overpass request short. Ways that cross a tile
#' border are kept once; only ways that touch `area` are kept. The result is
#' saved in the format of Overpass `convert` output (one LineString per way,
#' with the tags the pipeline uses), the same as a manual download.
#'
#' @param area sfc polygon (any CRS).
#' @param path Output file.
#' @param cfg Settings from [eem_config()].
#' @param tile_deg Tile size in degrees.
#' @return `path`, invisibly.
download_osm_paths <- function(area, path, cfg, tile_deg = 0.05) {
  area <- st_transform(area, 4326)
  bb <- st_bbox(area)
  grid <- st_make_grid(area, cellsize = tile_deg, offset = floor(bb[c("xmin", "ymin")] / tile_deg) * tile_deg)
  grid <- grid[lengths(st_intersects(grid, area)) > 0]
  keys <- c("highway", "surface", "tracktype", "foot", "access", "bicycle", "name")
  seen <- new.env(hash = TRUE)
  elements <- list()
  tmp <- tempfile(fileext = ".json")
  for (k in seq_along(grid)) {
    b <- st_bbox(grid[k])
    query <- sprintf(
      '[out:json][timeout:300];way["highway"](%.5f,%.5f,%.5f,%.5f);out tags geom;',
      b["ymin"], b["xmin"], b["ymax"], b["xmax"]
    )
    overpass_download(query, tmp, cfg)
    for (w in jsonlite::fromJSON(tmp, simplifyVector = FALSE)$elements) {
      id <- as.character(w$id)
      if (exists(id, envir = seen, inherits = FALSE) || length(w$geometry) < 2) next
      assign(id, TRUE, envir = seen)
      coords <- map(w$geometry, \(p) c(p$lon, p$lat))
      elements[[length(elements) + 1]] <- list(
        type = "way", id = w$id,
        geometry = list(type = "LineString", coordinates = coords),
        tags = map(set_names(keys), \(t) w$tags[[t]] %||% "")
      )
    }
    if (k %% 10 == 0) message(sprintf("  %d/%d tiles, %d ways", k, length(grid), length(elements)))
    Sys.sleep(1)
  }
  # keep the ways that touch the area
  lines <- map(elements, \(e) st_linestring(do.call(rbind, e$geometry$coordinates))) |> st_sfc(crs = 4326)
  inside <- lengths(st_intersects(lines, area)) > 0
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(
    list(version = 0.6, generator = "eemwandeling R pipeline (Overpass API)", elements = elements[inside]),
    path, auto_unbox = TRUE, digits = I(10)
  )
  message(sprintf("  %d ways in the corridor -> %s", sum(inside), path))
  invisible(path)
}

#' Download the OSM paths and hiking routes when missing
#'
#' @param cfg Settings from [eem_config()].
#' @param raw_osm Folder for the OSM downloads.
#' @return `raw_osm`, invisibly.
download_osm <- function(cfg, raw_osm = file.path(cfg$raw, "osm")) {
  paden <- file.path(raw_osm, "eem_osm_paden.json")
  if (!file.exists(paden) || file.size(paden) == 0) {
    message("OSM paths: downloading from Overpass (a few minutes)")
    download_osm_paths(osm_area(cfg), paden, cfg)
    writeLines(
      sprintf("OpenStreetMap (ODbL) via Overpass API, downloaded %s", Sys.Date()),
      file.path(raw_osm, "eem_osm_paden.txt")
    )
  }
  routes <- file.path(raw_osm, "eem_osm_wandelroutes.json")
  if (!file.exists(routes) || file.size(routes) == 0) {
    b <- cfg$bbox_wgs84
    query <- sprintf(
      '[out:json][timeout:600];relation[route=hiking][network~"lwn|rwn|nwn"](%s,%s,%s,%s);out geom;',
      b[2], b[1], b[4], b[3]
    )
    message("OSM hiking routes: downloading from Overpass")
    overpass_download(query, routes, cfg)
  }
  invisible(raw_osm)
}

#' Value of a tag for each way
#'
#' @param tags List of tag lists.
#' @param key Tag name.
#' @return Character vector, `NA` where absent or empty.
tag_values <- function(tags, key) {
  map_chr(tags, \(t) {
    v <- t[[key]]
    if (is.null(v) || length(v) == 0 || identical(v, "")) NA_character_ else as.character(v[[1]])
  })
}

#' Step 02b: build the OSM walking network (work/lagen.gpkg, layer wegen_osm)
#'
#' OSM ways meet at shared nodes that can lie mid-way, so every way is split at
#' coordinates used more than once. Ways on a hiking route relation get the
#' route names in `wandelroute`.
#'
#' @param cfg Settings from [eem_config()].
#' @return The network as sf, invisibly.
step_osm_network <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  raw_osm <- file.path(cfg$raw, "osm")
  download_osm(cfg, raw_osm)

  ways <- jsonlite::fromJSON(file.path(raw_osm, "eem_osm_paden.json"), simplifyVector = FALSE)$elements
  tags <- map(ways, "tags")
  tg <- \(k) tag_values(tags, k)
  hw <- tg("highway")
  foot <- tg("foot")
  access <- tg("access")
  ncoord <- map_int(ways, \(w) length(w$geometry$coordinates))
  keep <- !hw %in% osm_excluded & !foot %in% "no" &
    !(access %in% c("private", "no") & !foot %in% c("yes", "designated", "permissive")) &
    ncoord > 1
  ways <- ways[keep]
  tags <- tags[keep]

  # vertices of all ways, keyed on coordinates rounded to 7 decimals
  v <- tibble(
    w = rep(seq_along(ways), map_int(ways, \(w) length(w$geometry$coordinates))),
    lon = unlist(map(ways, \(w) map_dbl(w$geometry$coordinates, 1))),
    lat = unlist(map(ways, \(w) map_dbl(w$geometry$coordinates, 2)))
  ) |>
    mutate(key = str_c(sprintf("%.7f", lon), ",", sprintf("%.7f", lat))) |>
    add_count(key, name = "use") |>
    group_by(w) |>
    mutate(k = row_number(), n = n(), cut = k > 1 & k < n & use > 1) |>
    ungroup()
  # a cut vertex ends one segment and starts the next one: duplicate it
  segs <- bind_rows(
    v |> mutate(dup = 0L),
    v |> filter(cut) |> mutate(dup = 1L)
  ) |>
    arrange(w, k, dup) |>
    group_by(w) |>
    mutate(seg = cumsum(cut & dup == 1L) + 1L) |>
    ungroup() |>
    mutate(sid = str_c(w, "_", seg))
  seg_w <- segs |>
    distinct(sid, w, seg) |>
    arrange(w, seg)

  # hiking-route membership (Klompenpaden, Grebbeliniepad, LAW-routes)
  member <- list()
  route_rows <- list()
  rf <- file.path(raw_osm, "eem_osm_wandelroutes.json")
  if (file.exists(rf)) {
    for (r in jsonlite::fromJSON(rf, simplifyVector = FALSE)$elements) {
      t <- r$tags %||% list()
      op <- t$operator %||% ""
      soort <- if (str_detect(op, fixed("Klompenpaden"))) {
        "Klompenpad"
      } else {
        c(lwn = "lokale wandelroute", rwn = "streekpad", nwn = "LAW-route")[t$network %||% ""] %|% "wandelroute"
      }
      nm <- t$name %||% ""
      for (m in r$members %||% list()) {
        if (!identical(m$type, "way") || is.null(m$geometry) || length(m$geometry) < 2) next
        ref <- as.character(m$ref)
        member[[ref]] <- union(member[[ref]], nm)
        route_rows[[length(route_rows) + 1]] <- list(
          naam = nm, soort = unname(soort), beheerder = op, osm_relatie = r$id,
          lon = map_dbl(m$geometry, "lon"), lat = map_dbl(m$geometry, "lat")
        )
      }
    }
  }

  way_id <- map_dbl(ways, "id")
  cls <- osm_classify(tg("highway"), tg("surface"), tg("tracktype"), tg("bicycle"), tg("foot"))
  wr <- map_chr(as.character(way_id), \(id) {
    s <- member[[id]]
    if (is.null(s)) NA_character_ else na_if(str_c(sort(s, method = "radix"), collapse = "; "), "")
  })
  attrs <- tibble(
    osm_id = way_id,
    highway = tg("highway"),
    surface = tg("surface"),
    naam = tg("name"),
    typeweg = cls$typeweg,
    hoofdverkeersgebruik = cls$hoofdverkeersgebruik,
    verhardingstype = cls$verhardingstype,
    wandelroute = wr
  )
  # sfheaders keeps the order in which the ids first appear, which is the order of seg_w
  lines <- sfheaders::sfc_linestring(as.data.frame(segs), x = "lon", y = "lat", linestring_id = "sid")
  stopifnot(length(lines) == nrow(seg_w))
  network <- st_sf(attrs[seg_w$w, ], geometry = st_set_crs(lines, 4326)) |>
    st_transform(cfg$crs)

  gp <- file.path(cfg$work, "lagen.gpkg")
  write_layer(network, gp, "wegen_osm")
  len <- as.numeric(st_length(network)) / 1000
  message(sprintf(
    "wegen_osm: %d segments, %.0f km; on a marked walking route: %.0f km",
    nrow(network), sum(len), sum(len[!is.na(network$wandelroute)])
  ))

  if (length(route_rows) > 0) {
    rl <- map(route_rows, \(r) st_linestring(cbind(r$lon, r$lat))) |> st_sfc(crs = 4326)
    routes <- st_sf(
      naam = map_chr(route_rows, "naam"), soort = map_chr(route_rows, "soort"),
      beheerder = map_chr(route_rows, "beheerder"), osm_relatie = map_dbl(route_rows, "osm_relatie"),
      geometry = rl
    ) |>
      st_transform(cfg$crs) |>
      group_by(naam, soort, beheerder, osm_relatie) |>
      summarise(geometry = st_union(geometry), .groups = "drop")
    write_layer(routes, gp, "wandelroutes")
    print(count(st_drop_geometry(routes), soort))
  }
  invisible(network)
}

#' Replace `NA` (or `NULL`) by a default
#'
#' @param x Value.
#' @param y Default.
#' @return `x`, or `y` where `x` is missing.
`%|%` <- function(x, y) {
  if (is.null(x) || length(x) == 0 || is.na(x)) y else x
}
