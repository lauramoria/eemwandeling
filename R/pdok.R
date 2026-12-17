# Step 01: download open data from PDOK (no account needed).
#
# - BRT TOP10NL (Kadaster, CC BY 4.0) via the OGC API Features service:
#   waterways, roads/paths, treatment plants, and reference layers.
# - AHN DTM (Rijkswaterstaat, CC0) via WCS, resampled to `cfg$ahn_res` metres.

#' Split a lon/lat bounding box into n x n tiles
#'
#' Tiles are ordered column by column (west to east, then south to north
#' within a column), as in the Python version.
#'
#' @param bbox Numeric `c(xmin, ymin, xmax, ymax)`.
#' @param n Number of tiles per side.
#' @return A list of numeric bounding boxes.
bbox_tiles <- function(bbox, n = 4) {
  x0 <- bbox[1]
  y0 <- bbox[2]
  dx <- (bbox[3] - bbox[1]) / n
  dy <- (bbox[4] - bbox[2]) / n
  grid <- expand_grid(i = seq_len(n) - 1, k = seq_len(n) - 1)
  map2(grid$i, grid$k, \(i, k) c(x0 + dx * i, y0 + dy * k, x0 + dx * (i + 1), y0 + dy * (k + 1)))
}

#' URL of the link with relation "next" in an OGC API response, if any
#'
#' @param page Parsed JSON page.
#' @return A URL or `NULL`.
next_link <- function(page) {
  hit <- keep(page$links %||% list(), \(l) identical(l$rel, "next"))
  if (length(hit) > 0) hit[[1]]$href else NULL
}

#' Text value of a property, for tests on strings
#'
#' TOP10NL returns some attributes as arrays; those are pasted together so a
#' substring test works as in Python (`"x" in (value or "")`).
#'
#' @param x Property value (string, list or `NULL`).
#' @return A single string, `""` when missing.
prop_text <- function(x) {
  if (is.null(x) || length(x) == 0) {
    return("")
  }
  paste(unlist(x), collapse = "|")
}

#' Read all pages of one PDOK request
#'
#' Leaves out features seen before (an object that crosses a tile border is
#' returned for each tile) and features for which `keep(properties)` is not
#' `TRUE`.
#'
#' @param url First page (OGC API Features).
#' @param seen Environment with the `lokaal_id` of the features so far; updated here.
#' @param keep Function of the property list returning `TRUE` or `FALSE`.
#' @param props Names of the properties to keep; a named vector renames them.
#' @param cfg Settings from [eem_config()].
#' @return A list of GeoJSON features.
read_pdok_pages <- function(url, seen, keep, props, cfg) {
  feats <- list()
  while (!is.null(url)) {
    page <- get_json(url, cfg)
    for (f in page$features) {
      p <- f$properties
      lid <- as.character(p$lokaal_id %||% "")
      if (exists(lid, envir = seen, inherits = FALSE) || !isTRUE(keep(p))) next
      assign(lid, TRUE, envir = seen)
      feats[[length(feats) + 1]] <- list(type = "Feature", geometry = f$geometry, properties = map(props, \(k) p[[k]]))
    }
    url <- next_link(page)
  }
  feats
}

#' Page through a TOP10NL collection tile by tile
#'
#' Keeps the features for which `keep(properties)` is `TRUE`, each with only
#' `lokaal_id` and the properties in `props`, and drops duplicates (features
#' that cross a tile border are returned for each tile).
#'
#' @param collection TOP10NL collection, e.g. `"waterdeel_lijn"`.
#' @param keep Function of the property list returning `TRUE` or `FALSE`.
#' @param props Names of the properties to keep.
#' @param bbox Lon/lat bounding box.
#' @param cfg Settings from [eem_config()].
#' @param n_tiles Tiles per side.
#' @return A list of GeoJSON features.
download_top10nl <- function(collection, keep, props, bbox, cfg, n_tiles = 4) {
  seen <- new.env(hash = TRUE)
  feats <- list()
  for (bb in bbox_tiles(bbox, n_tiles)) {
    url <- str_c(
      cfg$pdok_top10nl, collection, "/items?f=json&limit=1000&bbox=",
      str_c(sprintf("%.5f", bb), collapse = ",")
    )
    feats <- c(feats, read_pdok_pages(url, seen, keep, set_names(c("lokaal_id", props)), cfg))
    message(sprintf("  %s: %d features kept", collection, length(feats)))
  }
  feats
}

#' Download the AHN terrain model (DTM) from the PDOK WCS
#'
#' @param cfg Settings from [eem_config()].
#' @param path Output GeoTIFF.
#' @return `path`, invisibly.
download_ahn <- function(cfg, path) {
  b <- cfg$ahn_bbox_rd
  nx <- as.integer((b[3] - b[1]) / cfg$ahn_res)
  ny <- as.integer((b[4] - b[2]) / cfg$ahn_res)
  url <- sprintf(
    "%s?SERVICE=WCS&VERSION=2.0.1&REQUEST=GetCoverage&COVERAGEID=dtm_05m&FORMAT=image/tiff&SUBSET=x(%s,%s)&SUBSET=y(%s,%s)&SCALESIZE=x(%d),y(%d)",
    cfg$pdok_ahn_wcs, b[1], b[3], b[2], b[4], nx, ny
  )
  httr2::request(url) |>
    httr2::req_user_agent(cfg$user_agent) |>
    httr2::req_timeout(900) |>
    httr2::req_retry(max_tries = 3) |>
    httr2::req_perform(path = path)
  message(sprintf("  AHN: %d MB", file.size(path) %/% 1e6))
  invisible(path)
}

#' Step 01: download TOP10NL and AHN to data/raw
#'
#' Takes roughly 5-15 minutes.
#'
#' @param cfg Settings from [eem_config()].
#' @return The paths written, invisibly.
step_download_pdok <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  raw <- \(f) file.path(cfg$raw, f)
  named <- \(p) nzchar(prop_text(p$naamnl)) || nzchar(prop_text(p$naamofficieel)) ||
    identical(prop_text(p$hoofdafwatering), "ja")
  wprops <- c("naamnl", "naamofficieel", "breedteklasse", "hoofdafwatering", "typewater", "functie")
  bb <- cfg$bbox_wgs84
  get <- \(collection, keep, props, file, bbox = bb, n = 4) {
    download_top10nl(collection, keep, props, bbox, cfg, n) |>
      write_feature_collection(raw(file))
  }

  message("TOP10NL waterways (named or main drainage)")
  get("waterdeel_lijn", named, wprops, "top10nl_waterdeel_lijn.geojson")
  get("waterdeel_vlak", named, wprops, "top10nl_waterdeel_vlak.geojson")

  message("TOP10NL roads and paths (all except motorways, main roads and ferries)")
  walkable <- \(p) !str_detect(prop_text(p$typeweg), "autosnelweg|hoofdweg|veer")
  get(
    "wegdeel_hartlijn", walkable, c("typeweg", "verhardingstype", "hoofdverkeersgebruik", "naam"),
    "top10nl_wegdeel_hartlijn.geojson"
  )

  message("TOP10NL treatment plants")
  get(
    "functioneel_gebied_vlak", \(p) identical(prop_text(p$typefunctioneelgebied), "zuiveringsinstallatie"),
    c("typefunctioneelgebied", "naamnl"), "top10nl_zuiveringsinstallatie.geojson"
  )

  message("TOP10NL reference: main roads, railways, place and area names (wider frame)")
  ref <- cfg$bbox_ref_wgs84
  get(
    "wegdeel_hartlijn", \(p) str_detect(prop_text(p$typeweg), "autosnelweg|hoofdweg|regionale weg"),
    c("typeweg", "naam", "awegnummer", "nwegnummer", "hoogteniveau"), "top10nl_hoofdwegen.geojson",
    bbox = ref
  )
  get(
    "spoorbaandeel_lijn", \(p) TRUE, c("typespoorbaan", "vervoerfunctie", "hoogteniveau"),
    "top10nl_spoor.geojson",
    bbox = ref
  )
  has_name <- \(p) nzchar(prop_text(p$naamnl)) || nzchar(prop_text(p$naamofficieel))
  for (coll in c("plaats_vlak", "plaats_multivlak", "geografisch_gebied_vlak", "geografisch_gebied_multivlak")) {
    get(
      coll, has_name, c("naamnl", "naamofficieel", "typegebied", "typegeografischgebied", "aantalinwoners"),
      str_c("top10nl_", coll, ".geojson"),
      bbox = ref, n = 3
    )
  }

  message("AHN DTM via WCS")
  download_ahn(cfg, raw(sprintf("ahn_dtm_%dm_rd.tif", cfg$ahn_res)))
  invisible(list.files(cfg$raw, full.names = TRUE))
}
