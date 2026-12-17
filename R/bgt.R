# Step 03c: check every 10 m of the routes against the BGT (Basisregistratie
# Grootschalige Topografie).
#
# The BGT is the most precise map of the Netherlands (about 1:500-1:5000), kept
# by municipalities, provinces and water boards. Its road parts (wegdeel) are
# polygons, not lines, so they cannot be routed over directly; the routes run
# over the OSM network (step 03) and are checked here: every 10 m the route
# point is matched to the BGT road part it lies in, which gives its function
# (voetpad, fietspad, rijbaan, ...) and surface (onverhard, half verhard,
# open/gesloten verharding).
#
# Download: when data/raw/bgt/eem_bgt_wegdeel.json is missing it is fetched
# from the PDOK OGC API (no key): collection wegdeel, tiles of 0.006 degrees
# within 40 m of the routes, only current objects (without eind_registratie).
# The download date is written to data/raw/bgt/eem_bgt_wegdeel.txt. Delete the
# json to fetch it again, for example after the routes have changed.
#
# Run order: 03 -> 03c -> 04 -> 05 -> 07 -> 08 (step 03 rewrites the comparison
# table, so 03c must follow it).
#
# Outputs: work/routes.gpkg layer route_bgt; the km_* columns of
# output/Eemwandeling_route_vergelijking.csv are replaced by BGT figures (OSM
# figures kept as osm_km_*).

bgt_kinds <- c("voetpad", "fietspad", "onverhard pad", "onverharde weg", "weg", "geen BGT-weg")

#' Like numpy `arange(from, to, by)`: values from `from` up to, not including, `to`
#'
#' @param from,to,by Numbers.
#' @return Numeric vector.
arange <- function(from, to, by) {
  n <- ceiling((to - from) / by)
  if (n <= 0) numeric(0) else from + (seq_len(n) - 1) * by
}

#' Download current BGT road parts within `cfg$bgt_buffer_m` of the routes
#'
#' @param routes sfc of route lines (RD New).
#' @param path Output GeoJSON.
#' @param cfg Settings from [eem_config()].
#' @return `path`, invisibly.
download_bgt <- function(routes, path, cfg) {
  area <- st_union(st_buffer(routes, cfg$bgt_buffer_m, nQuadSegs = 16))
  area_wgs <- st_transform(area, 4326)
  b <- st_bbox(area_wgs)
  s <- cfg$bgt_tile_deg
  tiles <- expand_grid(x = arange(b[["xmin"]], b[["xmax"]], s), y = arange(b[["ymin"]], b[["ymax"]], s))
  boxes <- pmap(tiles, \(x, y) st_polygon(list(rbind(c(x, y), c(x + s, y), c(x + s, y + s), c(x, y + s), c(x, y))))) |>
    st_sfc(crs = 4326)
  hit <- suppressMessages(lengths(st_intersects(boxes, area_wgs)) > 0)
  tiles <- tiles[hit, ]
  message(sprintf("BGT: downloading %d tiles from PDOK (this takes a few minutes)", nrow(tiles)))
  seen <- new.env(hash = TRUE)
  feats <- list()
  for (i in seq_len(nrow(tiles))) {
    x <- tiles$x[i]
    y <- tiles$y[i]
    url <- sprintf("%swegdeel/items?f=json&limit=1000&bbox=%.6f,%.6f,%.6f,%.6f", cfg$pdok_bgt, x, y, x + s, y + s)
    while (!is.null(url)) {
      page <- get_json(url, cfg)
      for (f in page$features) {
        p <- f$properties
        lid <- as.character(p$lokaal_id %||% "")
        if (nzchar(prop_text(p$eind_registratie)) || exists(lid, envir = seen, inherits = FALSE)) next
        assign(lid, TRUE, envir = seen)
        feats[[length(feats) + 1]] <- list(
          type = "Feature", geometry = f$geometry,
          properties = list(lokaal_id = p$lokaal_id, functie = p$functie, fv = p$fysiek_voorkomen)
        )
      }
      url <- next_link(page)
    }
    if (i %% 25 == 0) message(sprintf("  %d/%d tiles, %d road parts", i, nrow(tiles), length(feats)))
  }
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  write_feature_collection(feats, path)
  writeLines(
    sprintf("PDOK BGT wegdeel (CC0 1.0), downloaded %s, %d road parts", Sys.Date(), length(feats)),
    sub("\\.json$", ".txt", path)
  )
  message(sprintf("  %d road parts -> %s", length(feats), path))
  invisible(path)
}

#' Kind of path from the BGT function and surface
#'
#' @param functie BGT `functie` (e.g. "voetpad", "fietspad", "rijbaan lokale weg").
#' @param fv BGT `fysiek_voorkomen` (surface).
#' @return Character vector with values from `bgt_kinds`.
bgt_kind <- function(functie, fv) {
  f <- str_to_lower(coalesce(functie, ""))
  onv <- fv %in% c("onverhard", "half verhard")
  case_when(
    str_starts(f, "voetpad") | f == "voetgangersgebied" ~ if_else(onv, "onverhard pad", "voetpad"),
    f == "ruiterpad" ~ "onverhard pad",
    str_starts(f, "fietspad") ~ if_else(onv, "onverhard pad", "fietspad"),
    f == "" ~ "geen BGT-weg",
    .default = if_else(onv, "onverharde weg", "weg")
  )
}

#' Check one route against the BGT, every `step` metres
#'
#' On a bridge or crossing a point can lie in two road parts: the most
#' path-like one is taken. Runs of equal kind become segments.
#'
#' @param line sfc LINESTRING of the route.
#' @param bgt sf of BGT road parts with columns `soort`, `functie`, `rk`.
#' @param step Distance between check points (m).
#' @return A list with `points` (tibble d, soort) and `segments` (sf).
check_route_bgt <- function(line, bgt, step) {
  len <- as.numeric(st_length(line))
  d <- arange(0, len, step)
  pts <- st_sf(d = d, geometry = st_line_interpolate(rep(line, length(d)), d))
  j <- st_join(pts, bgt[c("soort", "functie", "rk")], join = st_within, left = TRUE) |>
    st_drop_geometry() |>
    arrange(d, rk) |>
    distinct(d, .keep_all = TRUE) |>
    mutate(soort = coalesce(soort, "geen BGT-weg"), run = cumsum(soort != lag(soort, default = "")))
  runs <- j |>
    group_by(run) |>
    summarise(soort = first(soort), functie = first(functie), a = first(d), b = min(last(d) + step, len), .groups = "drop")
  geom <- map2(runs$a, runs$b, \(a, b) st_geometry(lwgeom::st_linesubstring(line, a / len, b / len))[[1]]) |>
    st_sfc(crs = st_crs(line))
  list(
    points = select(j, d, soort),
    segments = st_sf(
      soort = runs$soort, bgt_functie = runs$functie,
      km_van = round(runs$a / 1000, 2), km_tot = round(runs$b / 1000, 2),
      geometry = geom
    )
  )
}

#' Step 03c: BGT check of the routes
#'
#' @param cfg Settings from [eem_config()].
#' @return The updated comparison table, invisibly.
step_bgt_check <- function(cfg = eem_config()) {
  rg <- file.path(cfg$work, "routes.gpkg")
  routes <- read_layer(rg, "routes")
  stops <- read_layer(rg, "stopplaatsen_per_route")
  bgt_file <- file.path(cfg$raw, "bgt", "eem_bgt_wegdeel.json")
  if (!file.exists(bgt_file)) {
    download_bgt(st_geometry(routes), bgt_file, cfg)
  }
  rank <- c(voetpad = 0, `onverhard pad` = 0, fietspad = 1, `onverharde weg` = 2, weg = 3)
  bgt <- read_layer(bgt_file) |>
    st_transform(cfg$crs)
  bgt <- bgt[!st_is_empty(bgt), ] |>
    mutate(soort = bgt_kind(functie, fv), rk = coalesce(unname(rank[soort]), 4))

  segs <- list()
  stats <- list()
  for (k in seq_len(nrow(routes))) {
    r <- routes[k, ]
    res <- check_route_bgt(st_geometry(r), bgt, cfg$bgt_step_m)
    segs[[k]] <- mutate(res$segments, profiel = r$profiel, route = r$route, .before = 1)
    e01 <- stops |>
      filter(route == r$route, profiel == r$profiel, id == "E01") |>
      pull(km_langs_route)
    e01 <- e01[1] * 1000
    parts <- list(`bovenloop tot Amersfoort` = res$points$d < e01, Eem = res$points$d >= e01)
    stats[[k]] <- imap(parts, \(m, deel) {
      counts <- table(factor(res$points$soort[m], levels = bgt_kinds)) * cfg$bgt_step_m / 1000
      tibble(profiel = r$profiel, route = r$route, deel = deel, !!!set_names(np_round(as.numeric(counts), 1), str_c("bgt_", bgt_kinds)))
    }) |>
      bind_rows()
  }
  write_layer(bind_rows(segs), rg, "route_bgt")

  vgl_file <- file.path(cfg$out, "Eemwandeling_route_vergelijking.csv")
  osm_cols <- c("km_voetpad", "km_fietspad", "km_onverhard", "km_weg")
  vgl <- read_csv(vgl_file, show_col_types = FALSE) |>
    rename_with(\(x) str_c("osm_", x), all_of(osm_cols)) |>
    select(-starts_with("bgt_")) |>
    inner_join(bind_rows(stats), by = c("profiel", "route", "deel")) |>
    # figures used on the map and in the document: BGT. Paths that are not in
    # the BGT as road part (field and forest paths) count as unpaved path.
    mutate(
      km_voetpad = bgt_voetpad,
      km_fietspad = bgt_fietspad,
      km_onverhard = np_round(`bgt_onverhard pad` + `bgt_onverharde weg` + `bgt_geen BGT-weg`, 1),
      km_weg = bgt_weg
    )
  write_table(vgl, vgl_file)
  print(as.data.frame(select(vgl, profiel, route, deel, km, km_voetpad, km_fietspad, km_onverhard, km_weg, `bgt_geen BGT-weg`, osm_km_onverhard, osm_km_weg)), row.names = FALSE)
  invisible(vgl)
}

#' Explanation shown with every "pad niet in de BGT" check point
#'
#' Same meaning as the paragraph under "Te controleren" in web/index.html.
#'
#' @return Character scalar.
bgt_gap_note <- function() {
  paste(
    "Dit stuk staat in OpenStreetMap als pad, maar is in de BGT (de offici\u00eble kaart van de overheid)",
    "niet als weg of pad vastgelegd. Dat kan een olifantenpad zijn, een priv\u00e9pad of een pad dat er niet meer is.",
    "Veld-, bos- en graspaden ontbreken ook vaak in de BGT, terwijl ze gewoon te lopen zijn.",
    "Controleer dit stuk dus in het veld."
  )
}

#' Check points for route stretches that are not in the BGT
#'
#' Same rules as `checks()` in web/index.html: stretches less than `merge_km`
#' apart are merged and merged stretches shorter than `min_km` are left out.
#' Base R and {sf} only, so the export in GitHub Actions can use it.
#'
#' @param route_bgt sf of route segments with columns `route`, `profiel`,
#'   `soort`, `km_van` and `km_tot` (step 03c).
#' @param merge_km Largest gap between two stretches to merge (km).
#' @param min_km Shortest stretch to report (km).
#' @return An sf of points halfway the longest part of each stretch, with
#'   columns `profiel`, `route`, `km`, `soort` ("bgt") and `omschrijving`, or
#'   `NULL` when there are none.
bgt_gap_points <- function(route_bgt, merge_km = 0.03, min_km = 0.1) {
  if (is.null(route_bgt)) {
    return(NULL)
  }
  x <- route_bgt[route_bgt$soort == "geen BGT-weg", ]
  x <- x[order(x$profiel, x$route, x$km_van), ]
  if (nrow(x) == 0) {
    return(NULL)
  }
  key <- paste(x$profiel, x$route)
  n <- nrow(x)
  new <- c(TRUE, key[-1] != key[-n] | x$km_van[-1] - x$km_tot[-n] >= merge_km)
  nl <- \(v) format(v, decimal.mark = ",", trim = TRUE)
  points <- lapply(split(seq_len(n), cumsum(new)), \(i) {
    from <- x$km_van[i[1]]
    to <- max(x$km_tot[i])
    if (round(to - from, 2) < min_km) {
      return(NULL)
    }
    longest <- i[which.max(x$km_tot[i] - x$km_van[i])]
    line <- sf::st_cast(sf::st_transform(sf::st_geometry(x)[longest], 28992), "LINESTRING")[1]
    mid <- sf::st_cast(sf::st_line_sample(line, sample = 0.5), "POINT")
    sf::st_sf(
      profiel = x$profiel[longest], route = x$route[longest], km = from, soort = "bgt",
      omschrijving = sprintf(
        "Pad niet in de BGT, km %s tot %s (%.0f m): bestaat het pad, is het open, hoe is het verhard?",
        nl(from), nl(to), (to - from) * 1000
      ),
      geometry = sf::st_transform(mid, sf::st_crs(x))
    )
  })
  points <- Filter(Negate(is.null), points)
  if (length(points) == 0) NULL else do.call(rbind, unname(points))
}
