# Step 07: data for the interactive web map in web/ (the map itself is the
# template web/index.html; step 08 bundles both into one HTML file).
#
# Outputs: web/data.json and web/top10.json (roads and unpaved paths, WGS84,
#          simplified, loaded after the map is drawn). The background of the
#          map, web/rem_kaart.webp, comes from step 11.

#' Round all numbers in a nested list
#'
#' @param x List, vector or value.
#' @param digits Decimals.
#' @return `x` with every double rounded.
round_nested <- function(x, digits = 5) {
  if (is.list(x)) {
    x[] <- lapply(x, round_nested, digits = digits)
    x
  } else if (is.double(x)) {
    round(x, digits)
  } else {
    x
  }
}

#' Coordinates of an sfg as nested lists for GeoJSON
#'
#' @param g An sfg in WGS84.
#' @param digits Decimals.
#' @return A list with `type` and `coordinates`.
geojson_geometry <- function(g, digits) {
  pt <- \(m) lapply(seq_len(nrow(m)), \(i) round(unname(m[i, 1:2]), digits))
  cls <- class(g)[2]
  coords <- switch(cls,
    POINT = round(unname(as.numeric(g)[1:2]), digits),
    LINESTRING = pt(unclass(g)),
    MULTILINESTRING = lapply(g, pt),
    POLYGON = lapply(g, pt),
    MULTIPOLYGON = lapply(g, \(p) lapply(p, pt)),
    stop("unsupported geometry type: ", cls)
  )
  type <- c(
    POINT = "Point", LINESTRING = "LineString", MULTILINESTRING = "MultiLineString",
    POLYGON = "Polygon", MULTIPOLYGON = "MultiPolygon"
  )[[cls]]
  list(type = type, coordinates = coords)
}

#' Simplified GeoJSON FeatureCollection as a nested list
#'
#' Same as `gj()` in the Python version: simplify (topology preserving) in RD
#' New, drop empty geometries, project to WGS84, keep `cols`.
#'
#' @param x sf in RD New.
#' @param tol Simplification tolerance (m).
#' @param cols Property columns.
#' @param digits Decimals of the coordinates.
#' @return A list ready for [jsonlite::toJSON()].
geojson_list <- function(x, tol, cols, digits = 5) {
  g <- st_simplify(st_geometry(x), preserveTopology = TRUE, dTolerance = tol)
  keep <- !st_is_empty(g)
  props <- st_drop_geometry(x)[keep, cols, drop = FALSE]
  g <- st_transform(g[keep], 4326)
  feats <- map(seq_along(g), \(i) {
    p <- map(set_names(cols), \(k) {
      v <- props[[k]][i]
      if (length(v) == 0 || is.na(v)) NULL else if (is.double(v)) round(v, 5) else v
    })
    list(type = "Feature", properties = p, geometry = geojson_geometry(g[[i]], digits))
  })
  list(type = "FeatureCollection", features = feats)
}

#' Union of geometries per group (geopandas `dissolve`)
#'
#' @param x sf.
#' @param by Column.
#' @return sf with one row per value of `by`, sorted.
dissolve <- function(x, by) {
  x |>
    group_by(.data[[by]]) |>
    summarise(geometry = st_union(geometry), .groups = "drop") |>
    arrange(.data[[by]], .locale = "C")
}

#' Chaikin corner cutting
#'
#' @param m Matrix of coordinates (x, y).
#' @param n Number of iterations.
#' @return Smoothed matrix; first and last point are kept.
chaikin <- function(m, n = 2) {
  for (k in seq_len(n)) {
    a <- m[-nrow(m), , drop = FALSE]
    b <- m[-1, , drop = FALSE]
    q <- 0.75 * a + 0.25 * b
    r <- 0.25 * a + 0.75 * b
    inner <- matrix(t(cbind(q, r)), ncol = 2, byrow = TRUE)
    m <- rbind(m[1, ], inner, m[nrow(m), ])
  }
  m
}

#' Snap a line to a grid, like shapely `set_precision(line, grid)`
#'
#' Coordinates are rounded half up to multiples of `grid` (as GEOS does),
#' repeated points removed, and a collapsed line returns `NULL`.
#'
#' @param m Coordinate matrix of a LINESTRING.
#' @param grid Grid size (m).
#' @return Coordinate matrix or `NULL`.
snap_line <- function(m, grid) {
  m <- floor(m[, 1:2, drop = FALSE] / grid + 0.5) * grid
  keep <- c(TRUE, rowSums(abs(diff(m))) > 0)
  m <- m[keep, , drop = FALSE]
  if (nrow(m) < 2) NULL else m
}

#' Merge lines (shapely `linemerge`)
#'
#' @param lines List of coordinate matrices.
#' @return List of coordinate matrices of the merged lines.
merge_lines <- function(lines) {
  g <- st_line_merge(st_sfc(st_multilinestring(lines)))
  parts <- if (inherits(g[[1]], "LINESTRING")) list(g[[1]]) else map(seq_along(g[[1]]), \(i) st_linestring(g[[1]][[i]]))
  map(parts, \(p) unclass(p)[, 1:2, drop = FALSE])
}

#' Length of a line given as a coordinate matrix
#'
#' @param m Coordinate matrix.
#' @return Length.
line_length <- function(m) {
  sum(sqrt(rowSums(diff(m)^2)))
}

#' Curved label line for one water
#'
#' The longest merged part of the named line (bridging gaps up to 60 m at
#' culverts and bridges); waters mapped mostly as polygons get a line along
#' their main axis instead. Simplified, read west to east, smoothed, in WGS84
#' as `[lat, lon]` pairs.
#'
#' @param lines sfc of LINESTRINGs of this water.
#' @param all_water sf of all water features with this name (for the axis).
#' @return A list of `c(lat, lon)` pairs.
water_label_line <- function(lines, all_water) {
  snapped <- compact(map(lines, \(g) snap_line(unclass(g), 10)))
  merged <- merge_lines(snapped)
  if (length(merged) > 1) {
    parts <- merged[order(-map_dbl(merged, line_length))]
    main <- parts[[1]]
    for (p in parts[-1]) {
      n_main <- nrow(main)
      n_p <- nrow(p)
      pairs <- list(
        list(main[n_main, ], p[1, ]), list(main[n_main, ], p[n_p, ]),
        list(main[1, ], p[n_p, ]), list(main[1, ], p[1, ])
      )
      for (ab in pairs) {
        if (sqrt(sum((ab[[1]] - ab[[2]])^2)) < 60) {
          mm <- merge_lines(list(main, p, rbind(ab[[1]], ab[[2]])))
          if (length(mm) == 1) {
            main <- mm[[1]]
            break
          }
        }
      }
    }
    merged <- list(main)
  }
  part <- merged[[which.max(map_dbl(merged, line_length))]]
  if (line_length(part) < 1500) {
    # mostly mapped as polygons: order all pieces along the main axis
    rp <- st_coordinates(st_point_on_surface(st_geometry(all_water)))
    pts <- rbind(rp[, 1:2, drop = FALSE], part)
    ctr <- colMeans(pts)
    ax <- svd(sweep(pts, 2, ctr))$v[, 1]
    srt <- pts[order(sweep(pts, 2, ctr) %*% ax), , drop = FALSE]
    keep <- list()
    last <- NULL
    for (i in seq_len(nrow(srt))) {
      if (is.null(last) || sqrt(sum((srt[i, ] - last)^2)) > 300) {
        keep[[length(keep) + 1]] <- srt[i, ]
        last <- srt[i, ]
      }
    }
    if (length(keep) >= 2) part <- do.call(rbind, keep)
  }
  part <- unclass(st_simplify(st_sfc(st_linestring(part)), preserveTopology = TRUE, dTolerance = 120)[[1]])
  if (part[nrow(part), 1] < part[1, 1]) part <- part[nrow(part):1, , drop = FALSE]
  ll <- st_coordinates(st_transform(st_sfc(st_linestring(chaikin(part)), crs = 28992), 4326))
  map(seq_len(nrow(ll)), \(i) round(c(ll[i, "Y"], ll[i, "X"]), 5))
}

#' Label lines for the Eem-system waters
#'
#' The Eem is only a polygon in TOP10NL: its centre line is built from the
#' representative points of its pieces, ordered along the Eem part of route H.
#'
#' @param kern sf eem_systeem_lijn (column `naam`).
#' @param water sf of all water (work/lagen.gpkg, layer water).
#' @param route_h sfc LINESTRING of route H (profile water).
#' @return A list of `list(name, coordinates)`.
water_labels <- function(kern, water, route_h) {
  ev <- water |>
    filter(naam %in% "Eem") |>
    explode()
  ev <- ev[as.numeric(st_area(ev)) > 2000, ]
  rp <- st_point_on_surface(st_geometry(ev))
  rp <- rp[order(st_line_project(route_h, rp))]
  eem_line <- st_sf(naam = "Eem", geometry = st_sfc(st_linestring(st_coordinates(rp)[, 1:2]), crs = st_crs(kern)))
  all_lines <- bind_rows(select(kern, naam), eem_line) |>
    filter(!naam %in% "Eemnesservaart") |>
    explode() |>
    filter(as.character(st_geometry_type(geometry)) == "LINESTRING")
  names_sorted <- sort(unique(all_lines$naam), method = "radix")
  map(names_sorted, \(nm) {
    list(nm, water_label_line(st_geometry(all_lines)[all_lines$naam == nm], filter(water, naam %in% nm)))
  })
}

#' Bounds of a raster in latitude and longitude
#'
#' @param src Raster file; its extent in Web Mercator gives the bounds.
#' @return Map bounds `list(c(lat_s, lon_w), c(lat_n, lon_e))`.
map_bounds <- function(src) {
  e <- as.vector(terra::ext(terra::project(terra::rast(terra::rast(src)), "EPSG:3857")))
  ll <- sf::sf_project("EPSG:3857", "EPSG:4326", rbind(c(e[1], e[3]), c(e[2], e[4])))
  list(c(ll[1, 2], ll[1, 1]), c(ll[2, 2], ll[2, 1]))
}

#' Write a nested list as compact JSON
#'
#' @param x List.
#' @param path Output file.
#' @return `path`, invisibly.
write_compact_json <- function(x, path) {
  txt <- jsonlite::toJSON(x, auto_unbox = TRUE, digits = NA, null = "null", na = "null")
  writeBin(charToRaw(enc2utf8(as.character(txt))), path)
  invisible(path)
}

#' Data frame as a list of records (one named list per row)
#'
#' @param df Data frame.
#' @return List.
records <- function(df) {
  df <- as.data.frame(df)
  map(seq_len(nrow(df)), \(i) map(as.list(df[i, , drop = FALSE]), \(v) if (is.na(v)) NULL else v))
}

#' Data frame as a list of rows without names
#'
#' @param df Data frame.
#' @return List of unnamed lists.
row_values <- function(df) {
  df <- as.data.frame(df)
  map(seq_len(nrow(df)), \(i) unname(as.list(df[i, , drop = FALSE])))
}

#' Step 07: write web/data.json and web/top10.json
#'
#' @param cfg Settings from [eem_config()].
#' @return The data list, invisibly.
step_webmap <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  gp <- file.path(cfg$out, "Eemwandeling_kaartlagen.gpkg")
  lg <- file.path(cfg$work, "lagen.gpkg")
  rg <- file.path(cfg$work, "routes.gpkg")
  rd <- \(l) read_layer(gp, l)

  routes <- rd("routes")
  stops_route <- rd("stopplaatsen_per_route")
  stops <- rd("stopplaatsen")
  paden <- rd("wegen_en_paden")
  named <- rd("waterlopen_lijn") |>
    filter(!is.na(naam)) |>
    dissolve("naam")
  prof <- read_csv(file.path(cfg$out, "Eemwandeling_lengteprofielen.csv"), show_col_types = FALSE)
  vgl <- read_csv(file.path(cfg$out, "Eemwandeling_route_vergelijking.csv"), show_col_types = FALSE)
  kern <- rd("eem_systeem_lijn")
  lbl <- kern |>
    filter(naam != "Eemnesservaart")
  lbl_pts <- map(st_geometry(lbl), \(g) {
    parts <- if (inherits(g, "MULTILINESTRING")) map(seq_along(g), \(i) st_linestring(g[[i]])) else list(g)
    longest <- parts[[which.max(map_dbl(parts, \(p) as.numeric(st_length(st_sfc(p)))))]]
    st_line_interpolate(st_sfc(longest, crs = 28992), 0.5, normalized = TRUE)[[1]]
  }) |>
    st_sfc(crs = 28992) |>
    st_transform(4326) |>
    st_coordinates()

  water_all <- read_layer(lg, "water")
  route_h <- read_layer(rg, "routes") |>
    filter(route == "H", profiel == "water") |>
    st_geometry()
  landschap <- read_csv(file.path(cfg$data, "landschapsnamen.csv"), show_col_types = FALSE)

  paden_kind <- paden |>
    filter(soort_pad == "onverhard pad") |>
    dissolve("soort_pad")
  wegen <- paden |>
    filter(soort_pad == "weg", typeweg %in% c("regionale weg", "lokale weg", "straat")) |>
    dissolve("typeweg")
  route_bgt <- if (has_layer(rg, "route_bgt")) {
    geojson_list(read_layer(rg, "route_bgt"), 3, c("profiel", "route", "soort", "km_van", "km_tot"))
  } else {
    list(type = "FeatureCollection", features = list())
  }
  wr <- rd("wandelroutes")
  st_geometry(wr) <- st_simplify(st_geometry(wr), preserveTopology = TRUE, dTolerance = 4)
  name_types <- c("woonkern", "deelkern", "buurtschap", "gehucht", "polder", "heuvel, berg", "heidegebied")
  namen <- rd("namen") |>
    st_transform(4326)
  nxy <- st_coordinates(namen)
  namen_list <- map(which(namen$type %in% name_types), \(i) list(namen$naam[i], namen$type[i], round(nxy[i, "Y"], 4), round(nxy[i, "X"], 4)))
  profile <- prof |>
    group_by(route, profiel) |>
    group_map(\(g, key) {
      g <- g[seq(1, nrow(g), by = 2), ]
      map2(g$km, g$maaiveld_m_nap, \(a, b) c(a, b))
    }, .keep = FALSE)
  prof_keys <- prof |>
    distinct(route, profiel) |>
    arrange(route, profiel) |>
    mutate(key = str_c(route, "_", profiel)) |>
    pull(key)

  d <- list(
    routes = geojson_list(routes, 4, c("route", "profiel", "naam", "km")),
    stops = geojson_list(stops, 1, c("id", "naam", "categorie", "verhaal", "goed", "speelt", "let_op", "routes", "positie", "bron")),
    stopkm = records(st_drop_geometry(stops_route)[c("id", "route", "profiel", "km_langs_route", "afstand_tot_route_m")]),
    dagen = records(web_days(cfg, stops_route, routes)),
    rwzi = geojson_list(rd("rwzi"), 1, c("naam", "eem_systeem", "toelichting")),
    kern_l = geojson_list(kern, 6, "naam"),
    kern_v = geojson_list(rd("eem_systeem_vlak"), 6, "naam"),
    water = geojson_list(named, 12, "naam"),
    labels = map(seq_len(nrow(lbl)), \(i) list(lbl$naam[i], lbl_pts[i, "Y"], lbl_pts[i, "X"])),
    beeklabels = water_labels(kern, water_all, route_h),
    route_bgt = route_bgt,
    wandelroutes = geojson_list(wr, 5, c("naam", "soort")),
    landschap = row_values(landschap[c("naam", "lat", "lon", "grootte", "ligging")]),
    profiel = set_names(profile, prof_keys),
    vergelijking = records(vgl),
    beschrijving = records(read_csv(file.path(cfg$data, "route_beschrijving.csv"), show_col_types = FALSE)),
    bronnen = records(read_csv(file.path(cfg$data, "bronnen.csv"), col_types = cols(.default = "c"), na = character())),
    controle = geojson_list(rd("controlepunten"), 1, c("profiel", "route", "km", "soort", "omschrijving", "veldoordeel", "velddatum")),
    watermensen = geojson_list(rd("water_en_mensen"), 1, c("naam", "soort", "toelichting", "adres", "bron")),
    namen = namen_list
  )
  d$bounds <- map_bounds(file.path(cfg$out, "Eemwandeling_hoogte_beekdal_RD.tif"))

  hw <- rd("hoofdwegen") |>
    dissolve("typeweg")
  sp <- rd("spoor") |>
    mutate(s = 1) |>
    dissolve("s")
  top10 <- list(
    paden = geojson_list(paden_kind, 5, "soort_pad", digits = 4),
    wegen = geojson_list(wegen, 8, "typeweg", digits = 4),
    hoofdwegen = geojson_list(hw, 15, "typeweg", digits = 4),
    spoor = geojson_list(sp, 15, character(0), digits = 4)
  )
  write_compact_json(top10, file.path(cfg$web, "top10.json"))
  write_compact_json(round_nested(d), file.path(cfg$web, "data.json"))
  size <- \(f) round(file.size(file.path(cfg$web, f)) / 1e6, 2)
  message(sprintf("web/data.json %s MB; top10 %s MB", size("data.json"), size("top10.json")))
  invisible(d)
}

#' Three-day routes for the web map
#'
#' @param cfg Settings from [eem_config()].
#' @param stops_route,routes Layers `stopplaatsen_per_route` and `routes` (RD).
#' @return Data frame for `dagen` in data.json, with the WGS84 position of the
#'   start and end of each day and the names of its stops (`stops_namen`).
web_days <- function(cfg, stops_route, routes) {
  d <- read_days(cfg, stops_route, routes)
  lonlat <- \(x, y) st_coordinates(st_transform(st_as_sf(tibble(x = x, y = y), coords = c("x", "y"), crs = st_crs(routes)), 4326))
  van_ll <- lonlat(d$van_x, d$van_y)
  tot_ll <- lonlat(d$tot_x, d$tot_y)
  d |>
    mutate(
      stops = coalesce(stops, ""),
      stops_namen = day_stops_text(stops, distinct(st_drop_geometry(stops_route), id, naam)),
      van_lon = round(van_ll[, 1], 5), van_lat = round(van_ll[, 2], 5),
      tot_lon = round(tot_ll[, 1], 5), tot_lat = round(tot_ll[, 2], 5)
    ) |>
    select(route, profiel, naam, dag, van, tot, van_naam, tot_naam, km_van, km_tot, km, stops, stops_namen, van_lon, van_lat, tot_lon, tot_lat)
}
