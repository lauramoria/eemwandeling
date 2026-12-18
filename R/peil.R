#' Water level areas (peilgebieden) with their target levels
#'
#' Helpers for step 14: an optional web map layer with the water level areas
#' of Waterschap Vallei en Veluwe and, where available, their target levels
#' (streefpeilen) in m NAP.
#'
#' Two open sources are supported:
#'
#' * PDOK "Waterschappen Waterbeheergebieden IMWA", collection
#'   `peilbesluitgebied` (Het Waterschapshuis, CC BY-SA 4.0): the areas of the
#'   level decree, one per weir, without level values.
#' * The ArcGIS layer "Peilvakken" of Waterschap Vallei en Veluwe (from its
#'   asset register DAMO): the same kind of areas with a maximum and a minimum
#'   target level (`WS_MIN_PEIL`, `WS_MAX_PEIL`), a lower and upper limit
#'   (`WS_ONDERGRENSPEIL`, `WS_BOVENGRENSPEIL`) and the basis of the level
#'   (`WS_TYPEPEILVAK`: peilenplan or peilbesluit). The layer has no summer or
#'   winter level and does not say whether a level is flexible or natural;
#'   the maps therefore show the range as it is. The layer states no licence,
#'   only "Waterschap Vallei en Veluwe".
#'
#' @name peil
NULL

`%||%` <- function(a, b) if (is.null(a)) b else a

peil_pdok_url <- paste0(
  "https://api.pdok.nl/hwh/waterschappen-waterbeheergebieden-imwa/ogc/v1/",
  "collections/peilbesluitgebied/items"
)

peil_arcgis_url <- paste0(
  "https://services1.arcgis.com/ug8NBKcLHVNmdmdt/arcgis/rest/services/",
  "Peilvakken/FeatureServer/0/query"
)

#' Fields read from the ArcGIS layer "Peilvakken"
#' @export
peil_arcgis_fields <- c(
  "CODE", "NAAM", "WS_REGELKUNSTWERK", "WS_MAX_PEIL", "WS_MIN_PEIL",
  "WS_ONDERGRENSPEIL", "WS_BOVENGRENSPEIL", "WS_TYPEPEILVAK"
)

#' Coded values of `WS_TYPEPEILVAK` (domain PUB_WS_type_Peilvak)
#' @export
peil_types <- c("1" = "peilenplan", "2" = "peilbesluit")

#' Colour classes of the target level (m NAP)
#'
#' Upper bounds of the classes and their colours, from the low polders near
#' the Eemmeer (green) to the upper reaches on the Veluwe and the Utrechtse
#' Heuvelrug (dark blue). The last class has no upper bound.
#' @export
peil_classes <- data.frame(
  upper = c(0, 1, 2.5, 5, 7.5, 10, 15, Inf),
  label = c("< 0", "0 tot 1", "1 tot 2,5", "2,5 tot 5", "5 tot 7,5", "7,5 tot 10", "10 tot 15", "\u2265 15"),
  colour = c("#1a9850", "#91cf60", "#d9ef8b", "#fee08b", "#fdae61", "#9ecae1", "#4292c6", "#08519c"),
  stringsAsFactors = FALSE
)

#' Clean a level column
#'
#' The asset register uses placeholder values (999, -999, 0 in some fields)
#' for "unknown". Values outside a plausible range for this area are set to
#' `NA`.
#'
#' @param x Numeric levels in m NAP.
#' @param range Plausible range (m NAP).
#' @return Numeric vector with `NA` for missing or placeholder values.
peil_clean <- function(x, range = c(-5, 60)) {
  x <- suppressWarnings(as.numeric(x))
  x[!is.finite(x) | x %in% c(999, -999, 9999, -9999) | x < range[1] | x > range[2]] <- NA
  x
}

#' Target level range of each area
#'
#' Cleans the minimum and maximum target level. When only one of the two is
#' known, both get that value. `vast` is `TRUE` when minimum and maximum are
#' equal (one target level, no range).
#'
#' @param min_peil,max_peil Numeric levels in m NAP (raw values).
#' @return A data frame with `peil_min`, `peil_max` and `vast`.
peil_range <- function(min_peil, max_peil) {
  lo <- peil_clean(min_peil)
  hi <- peil_clean(max_peil)
  lo <- ifelse(is.na(lo), hi, lo)
  hi <- ifelse(is.na(hi), lo, hi)
  swap <- !is.na(lo) & lo > hi
  tmp <- lo[swap]
  lo[swap] <- hi[swap]
  hi[swap] <- tmp
  data.frame(peil_min = lo, peil_max = hi, vast = !is.na(lo) & abs(hi - lo) < 1e-6)
}

#' Colour class of a level
#'
#' @param x Numeric levels in m NAP (`NA` allowed).
#' @param classes Classes as [peil_classes].
#' @return Index into `classes` (integer, `NA` for missing levels).
peil_class <- function(x, classes = peil_classes) {
  out <- findInterval(x, c(-Inf, classes$upper), left.open = TRUE)
  out[is.na(x)] <- NA_integer_
  as.integer(out)
}

#' Parse a GeoJSON string as sf
#'
#' @param txt GeoJSON text.
#' @return sf.
peil_read_geojson <- function(txt) {
  f <- tempfile(fileext = ".geojson")
  on.exit(unlink(f))
  writeLines(txt, f, useBytes = TRUE)
  sf::st_read(f, quiet = TRUE)
}

#' Read all pages of an OGC API Features request as one sf
#'
#' @param url First page.
#' @param user_agent User agent for the requests.
#' @return sf in WGS84 (empty sf when there are no features).
peil_read_ogc <- function(url, user_agent = "eemwandeling-kaart/1.0") {
  pages <- list()
  while (!is.null(url)) {
    txt <- httr2::request(url) |>
      httr2::req_user_agent(user_agent) |>
      httr2::req_timeout(300) |>
      httr2::req_retry(max_tries = 4) |>
      httr2::req_perform() |>
      httr2::resp_body_string()
    pages[[length(pages) + 1]] <- peil_read_geojson(txt)
    links <- jsonlite::fromJSON(txt, simplifyVector = FALSE)$links
    nxt <- Filter(\(l) identical(l$rel, "next"), links %||% list())
    url <- if (length(nxt) > 0) nxt[[1]]$href else NULL
  }
  do.call(rbind, pages)
}

#' Level decree areas from PDOK (geometry and name only)
#'
#' @param bbox Numeric `c(lon_min, lat_min, lon_max, lat_max)`.
#' @param water_board Name of the water manager to keep.
#' @param user_agent User agent.
#' @return sf (RD New) with `code`, `naam` and empty level columns, as
#'   [peil_fetch_arcgis()].
peil_fetch_pdok <- function(bbox, water_board = "Waterschap Vallei en Veluwe",
                            user_agent = "eemwandeling-kaart/1.0") {
  url <- paste0(peil_pdok_url, "?f=json&limit=1000&bbox=", paste(bbox, collapse = ","))
  x <- peil_read_ogc(url, user_agent)
  x <- x[x$waterbeheerder %in% water_board, ]
  sf::st_sf(
    code = x$code,
    naam = dplyr::na_if(x$naam, ""),
    kunstwerk = NA_character_,
    max_peil = NA_real_,
    min_peil = NA_real_,
    ondergrens = NA_real_,
    bovengrens = NA_real_,
    type = NA_integer_,
    geometry = sf::st_transform(sf::st_geometry(x), 28992)
  )
}

#' Water level areas with levels from the ArcGIS layer of the water board
#'
#' @param bbox Numeric `c(lon_min, lat_min, lon_max, lat_max)`.
#' @param user_agent User agent.
#' @param page_size Records per request (the service allows 2000).
#' @return sf (RD New) with `code`, `naam`, `kunstwerk`, `max_peil`, `min_peil`,
#'   `ondergrens`, `bovengrens` and `type`.
peil_fetch_arcgis <- function(bbox, user_agent = "eemwandeling-kaart/1.0", page_size = 1000) {
  pages <- list()
  offset <- 0
  repeat {
    req <- httr2::request(peil_arcgis_url) |>
      httr2::req_url_query(
        where = "1=1",
        geometry = paste(bbox, collapse = ","),
        geometryType = "esriGeometryEnvelope",
        inSR = 4326,
        spatialRel = "esriSpatialRelIntersects",
        outFields = paste(peil_arcgis_fields, collapse = ","),
        outSR = 4326,
        orderByFields = "OBJECTID",
        resultOffset = offset,
        resultRecordCount = page_size,
        f = "geojson"
      ) |>
      httr2::req_user_agent(user_agent) |>
      httr2::req_timeout(300) |>
      httr2::req_retry(max_tries = 4)
    txt <- httr2::resp_body_string(httr2::req_perform(req))
    page <- peil_read_geojson(txt)
    if (nrow(page) == 0) break
    pages[[length(pages) + 1]] <- page
    offset <- offset + nrow(page)
    if (nrow(page) < page_size) break
  }
  x <- do.call(rbind, pages)
  sf::st_sf(
    code = x$CODE,
    naam = dplyr::na_if(trimws(x$NAAM), ""),
    kunstwerk = dplyr::na_if(trimws(x$WS_REGELKUNSTWERK), ""),
    max_peil = as.numeric(x$WS_MAX_PEIL),
    min_peil = as.numeric(x$WS_MIN_PEIL),
    ondergrens = as.numeric(x$WS_ONDERGRENSPEIL),
    bovengrens = as.numeric(x$WS_BOVENGRENSPEIL),
    type = as.integer(x$WS_TYPEPEILVAK),
    geometry = sf::st_transform(sf::st_geometry(x), 28992)
  )
}

#' Prepare the areas for the web map
#'
#' Adds the target level range, limits, basis and colour class (by the
#' maximum target level), keeps the areas that touch
#' `within` (e.g. the catchment of the Eem system), simplifies the outlines
#' and drops slivers.
#'
#' @param x sf (RD New) from [peil_fetch_pdok()] or [peil_fetch_arcgis()].
#' @param within Optional sf/sfc (RD New); areas that do not intersect it are dropped.
#' @param tol Simplification tolerance (m).
#' @param min_area Smallest area kept (m2).
#' @return sf (RD New) with `code`, `naam`, `kunstwerk`, `peil_min`,
#'   `peil_max`, `vast`, `ondergrens`, `bovengrens`, `grondslag`, `klasse`
#'   and `kleur`.
peil_prepare <- function(x, within = NULL, tol = 15, min_area = 2500) {
  x <- sf::st_make_valid(x)
  if (!is.null(within)) {
    hit <- lengths(sf::st_intersects(x, sf::st_union(sf::st_geometry(within)))) > 0
    x <- x[hit, ]
  }
  x <- x[as.numeric(sf::st_area(x)) >= min_area, ]
  r <- peil_range(x$min_peil, x$max_peil)
  x$peil_min <- round(r$peil_min, 2)
  x$peil_max <- round(r$peil_max, 2)
  x$vast <- r$vast
  x$ondergrens <- round(peil_clean(x$ondergrens), 2)
  x$bovengrens <- round(peil_clean(x$bovengrens), 2)
  x$grondslag <- unname(peil_types[as.character(x$type)])
  # the register sometimes holds an internal number instead of the structure's code
  x$kunstwerk[grepl("^[0-9]+$", x$kunstwerk)] <- NA
  x$klasse <- peil_class(x$peil_max)
  x$kleur <- ifelse(is.na(x$klasse), "#9e9e9e", peil_classes$colour[x$klasse])
  sf::st_geometry(x) <- sf::st_simplify(sf::st_geometry(x), preserveTopology = TRUE, dTolerance = tol)
  x <- x[!sf::st_is_empty(x), ]
  x[order(x$code), c(
    "code", "naam", "kunstwerk", "peil_min", "peil_max", "vast", "ondergrens", "bovengrens",
    "grondslag", "klasse", "kleur"
  )]
}

#' Legend of the level layer
#'
#' @param x Prepared areas from [peil_prepare()].
#' @param classes Classes as [peil_classes].
#' @return A list of `list(label, colour)`, only the classes that occur, plus
#'   "streefpeil onbekend" when some areas have no level.
peil_legend <- function(x, classes = peil_classes) {
  used <- sort(unique(stats::na.omit(x$klasse)))
  items <- lapply(used, \(i) list(label = classes$label[i], colour = classes$colour[i]))
  if (anyNA(x$klasse)) items[[length(items) + 1]] <- list(label = "streefpeil onbekend", colour = "#9e9e9e")
  items
}

#' Write the level layer for the web map (web/peil.json)
#'
#' @param x Prepared areas from [peil_prepare()].
#' @param path Output path.
#' @param source Text for the source line under the legend and in the popups.
#' @param digits Decimals of the WGS84 coordinates.
#' @return `path`, invisibly.
peil_write_web <- function(x, path, source, digits = 5) {
  g <- sf::st_transform(sf::st_geometry(x), 4326)
  props <- sf::st_drop_geometry(x)
  ring <- \(m) lapply(seq_len(nrow(m)), \(i) round(unname(m[i, 1:2]), digits))
  feats <- lapply(seq_along(g), \(i) {
    gi <- sf::st_cast(g[i], "MULTIPOLYGON")[[1]]
    p <- as.list(props[i, , drop = FALSE])
    p <- lapply(p, \(v) if (length(v) == 0 || is.na(v)) NULL else v)
    p$klasse <- NULL
    list(
      type = "Feature", properties = p,
      geometry = list(type = "MultiPolygon", coordinates = lapply(gi, \(poly) lapply(poly, ring)))
    )
  })
  out <- list(
    bron = source,
    met_peil = any(!is.na(x$peil_max)),
    legend = peil_legend(x),
    data = list(type = "FeatureCollection", features = feats)
  )
  jsonlite::write_json(out, path, auto_unbox = TRUE, digits = NA, null = "null")
  invisible(path)
}
