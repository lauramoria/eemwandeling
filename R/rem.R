#' Relative Elevation Model (REM) helpers for the Eem
#'
#' Functions to build a Relative Elevation Model of a river valley from AHN
#' (via PDOK WCS) and TOP10NL water polygons (via the PDOK OGC API). A REM shows
#' the height of the land relative to the river's own level instead of relative
#' to NAP, which brings out old channels, levees and floodplains.
#'
#' Method after Daniel Coe's QGIS tutorial: sample the river level, interpolate
#' it with inverse distance weighting (IDW) into a smooth "water surface", and
#' subtract that surface from the terrain model.
#'
#' @name rem
NULL

pdok_top10nl <- "https://api.pdok.nl/brt/top10nl/ogc/v1/collections/"
pdok_ahn_wcs <- "https://service.pdok.nl/rws/ahn/wcs/v1_0"

#' Download TOP10NL features from the PDOK OGC API
#'
#' Pages through one collection within a bounding box and keeps the features
#' whose (official or Dutch) name is in `names`.
#'
#' @param collection TOP10NL collection, e.g. `"waterdeel_vlak"`.
#' @param bbox_wgs84 Numeric `c(xmin, ymin, xmax, ymax)` in lon/lat.
#' @param names Character vector of water names to keep; `NULL` keeps all.
#' @param crs Output CRS (default RD New, EPSG:28992).
#' @return An `sf` object.
#' @export
pdok_features <- function(collection, bbox_wgs84, names = NULL, crs = 28992) {
  url <- paste0(
    pdok_top10nl, collection, "/items?f=json&limit=1000&bbox=",
    paste(sprintf("%.5f", bbox_wgs84), collapse = ",")
  )
  pages <- list()
  while (!is.null(url)) {
    resp <- httr2::request(url) |>
      httr2::req_user_agent("eemwandeling-rem/1.0") |>
      httr2::req_retry(max_tries = 4) |>
      httr2::req_perform()
    txt <- httr2::resp_body_string(resp)
    page <- sf::st_read(txt, quiet = TRUE)
    if (nrow(page) > 0) {
      pages[[length(pages) + 1]] <- page[, intersect(
        c("lokaal_id", "naamnl", "naamofficieel", "typewater", "breedteklasse"),
        names(page)
      )]
    }
    links <- jsonlite::fromJSON(txt)$links
    nxt <- links$href[links$rel == "next"]
    url <- if (length(nxt) == 1) nxt else NULL
  }
  out <- do.call(rbind, pages)
  out <- out[!duplicated(out$lokaal_id), ]
  if (!is.null(names)) {
    nm <- dplyr::coalesce(out$naamnl, out$naamofficieel)
    out <- out[!is.na(nm) & nm %in% names, ]
  }
  sf::st_transform(out, crs)
}

#' Download the AHN terrain model (DTM) from PDOK in tiles
#'
#' Requests the 0.5 m AHN DTM (`dtm_05m`) resampled by PDOK to `res` metres,
#' tile by tile, and merges the tiles into one raster. Water and buildings are
#' gaps (NA) in the DTM.
#'
#' @param bbox_rd Numeric `c(xmin, ymin, xmax, ymax)` in RD New metres.
#' @param res Cell size in metres.
#' @param tile_m Tile size in metres.
#' @param dir Folder for the downloaded tiles (re-used when present).
#' @return A `SpatRaster` in EPSG:28992.
#' @export
ahn_dtm <- function(bbox_rd, res = 2, tile_m = 5000, dir = tempdir()) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  xs <- seq(bbox_rd[1], bbox_rd[3] - 1, by = tile_m)
  ys <- seq(bbox_rd[2], bbox_rd[4] - 1, by = tile_m)
  files <- character()
  for (x0 in xs) {
    for (y0 in ys) {
      x1 <- min(x0 + tile_m, bbox_rd[3])
      y1 <- min(y0 + tile_m, bbox_rd[4])
      f <- file.path(dir, sprintf("ahn_dtm_%sm_%d_%d.tif", res, x0, y0))
      if (!file.exists(f)) {
        url <- sprintf(
          paste0(
            "%s?SERVICE=WCS&VERSION=2.0.1&REQUEST=GetCoverage&COVERAGEID=dtm_05m",
            "&FORMAT=image/tiff&SUBSET=x(%d,%d)&SUBSET=y(%d,%d)&SCALESIZE=x(%d),y(%d)"
          ),
          pdok_ahn_wcs, x0, x1, y0, y1, (x1 - x0) / res, (y1 - y0) / res
        )
        httr2::request(url) |>
          httr2::req_user_agent("eemwandeling-rem/1.0") |>
          httr2::req_retry(max_tries = 4) |>
          httr2::req_timeout(600) |>
          httr2::req_perform(path = f)
      }
      files <- c(files, f)
    }
  }
  dtm <- terra::merge(terra::sprc(lapply(files, terra::rast)))
  terra::crs(dtm) <- "EPSG:28992"
  dtm[dtm > 1000 | dtm < -100] <- NA # nodata values of the service
  names(dtm) <- "dtm"
  dtm
}

#' Sample the river level along the banks
#'
#' Places points every `spacing` metres on the outline of the river polygons and
#' takes, for each point, a low quantile of the terrain within `bank_width`
#' metres. The lowest land right next to the water approximates the water level
#' and is robust against dikes, quays and gaps.
#'
#' @param dtm `SpatRaster` terrain model.
#' @param river `sf` polygons of the river.
#' @param spacing Distance between sample points (m).
#' @param bank_width Search radius around each point (m).
#' @param prob Quantile of the terrain heights within the radius.
#' @return An `sf` point layer with column `z` (m NAP).
#' @export
river_level_points <- function(dtm, river, spacing = 50, bank_width = 20, prob = 0.05) {
  outline <- river |>
    sf::st_union() |>
    sf::st_cast("MULTILINESTRING") |>
    sf::st_cast("LINESTRING")
  pts <- sf::st_line_sample(outline, density = 1 / spacing) |>
    sf::st_cast("POINT") |>
    sf::st_sf(geometry = _)
  zone <- terra::vect(sf::st_buffer(pts, bank_width))
  z <- terra::extract(
    dtm, zone,
    fun = function(v, ...) stats::quantile(v, prob, na.rm = TRUE, names = FALSE)
  )
  pts$z <- z[[2]]
  pts[is.finite(pts$z), ]
}

#' Interpolate points to a smooth surface with inverse distance weighting
#'
#' Uses the `k` nearest points per cell on a coarse grid (`coarse_res`) and
#' resamples the result bilinearly to the template. The river level varies only
#' slowly, so a coarse grid is enough and much faster.
#'
#' @param pts `sf` points with column `z`.
#' @param template `SpatRaster` defining extent and resolution of the output.
#' @param k Number of nearest points.
#' @param power IDW power.
#' @param coarse_res Cell size of the interpolation grid (m).
#' @return A `SpatRaster` with the interpolated surface.
#' @export
idw_surface <- function(pts, template, k = 12, power = 2, coarse_res = 50) {
  coarse <- terra::rast(terra::ext(template), resolution = coarse_res, crs = terra::crs(template))
  xy <- sf::st_coordinates(pts)
  cells <- terra::xyFromCell(coarse, seq_len(terra::ncell(coarse)))
  k <- min(k, nrow(xy))
  nn <- FNN::get.knnx(xy, cells, k = k)
  w <- 1 / pmax(nn$nn.dist, 1)^power
  zmat <- matrix(pts$z[nn$nn.index], ncol = k)
  terra::values(coarse) <- rowSums(w * zmat) / rowSums(w)
  out <- terra::resample(coarse, template, method = "bilinear")
  names(out) <- "river_level"
  out
}

#' Relative elevation: terrain minus river level
#'
#' @param dtm `SpatRaster` terrain model.
#' @param level `SpatRaster` interpolated river level on the same grid.
#' @return A `SpatRaster` with height above the river (m).
#' @export
relative_elevation <- function(dtm, level) {
  rem <- dtm - level
  names(rem) <- "rem"
  rem
}

#' Fill small gaps in a terrain model
#'
#' Buildings and ditches are NA in the AHN DTM. A few focal mean passes fill
#' them so the image has no holes; open water is masked again afterwards.
#'
#' @param r `SpatRaster`.
#' @param passes Number of 5 x 5 focal passes.
#' @return The filled `SpatRaster`.
#' @export
fill_gaps <- function(r, passes = 4) {
  for (i in seq_len(passes)) {
    r <- terra::focal(r, w = 5, fun = "mean", na.policy = "only", na.rm = TRUE)
  }
  r
}

#' Signed power stretch
#'
#' `sign(x) * abs(x)^gamma`: with `gamma < 1` small differences near the river
#' level get more colours than large ones far above or below it.
#'
#' @param x Numeric vector or `SpatRaster`.
#' @param gamma Exponent.
#' @return `x` stretched.
#' @export
signed_stretch <- function(x, gamma = 0.5) {
  sign(x) * abs(x)^gamma
}

#' Colours for the REM image
#'
#' Two styles. `"blauw"`: light at and below the river level, dark higher up
#' (the usual REM look). `"boven-onder"`: land below the river level in earth
#' tones, land above it in blues, white at the river level. Colours are spread
#' over the stretched range so that the river level falls exactly on white.
#'
#' @param range Numeric `c(min, max)` in metres relative to the river.
#' @param gamma Stretch exponent, see [signed_stretch()].
#' @param style `"blauw"` or `"boven-onder"`.
#' @param n Number of colours.
#' @return Character vector of `n` hex colours from `range[1]` to `range[2]`.
#' @export
rem_palette <- function(range = c(-4, 6), gamma = 0.5, style = c("boven-onder", "blauw"), n = 256) {
  style <- match.arg(style)
  above <- c("#ffffff", "#bfe3ea", "#4fa3c0", "#24557f", "#14213f", "#0b0d1a")
  below <- if (style == "blauw") {
    c("#f7fbff", "#f2f8fb", "#e6f2f6", "#d9edf2", "#ffffff")
  } else {
    c("#6b3e1f", "#b5793b", "#e6c07b", "#f4ecd8", "#ffffff")
  }
  lim <- signed_stretch(range, gamma)
  n_below <- round(n * max(0, -lim[1]) / diff(lim))
  c(
    grDevices::colorRampPalette(below)(n_below),
    grDevices::colorRampPalette(above)(n - n_below)
  )
}

#' Render a REM as a PNG with hillshade
#'
#' @param rem `SpatRaster` relative elevation (m).
#' @param dtm `SpatRaster` filled terrain, for the hillshade.
#' @param water `sf` water polygons, drawn on top.
#' @param file Output PNG path.
#' @param range Numeric `c(min, max)` of the colour scale (m).
#' @param gamma Stretch exponent, see [signed_stretch()].
#' @param style Colour style, see [rem_palette()].
#' @param width Image width in pixels.
#' @param title,caption Text for the image; `caption` may hold line breaks.
#' @return `file`, invisibly.
#' @export
render_rem <- function(rem, dtm, water, file, range = c(-4, 6), gamma = 0.5,
                       style = "boven-onder", width = 3000, title = NULL, caption = NULL) {
  slope <- terra::terrain(dtm * 3, "slope", unit = "radians")
  aspect <- terra::terrain(dtm * 3, "aspect", unit = "radians")
  shade <- terra::shade(slope, aspect, angle = 40, direction = 315)
  stretched <- signed_stretch(terra::clamp(rem, range[1], range[2], values = TRUE), gamma)
  lim <- signed_stretch(range, gamma)
  cols <- rem_palette(range, gamma, style)
  bg <- "#0b0d1a"
  map_h <- round(width * terra::nrow(rem) / terra::ncol(rem))
  foot_h <- round(width * 0.12)
  ragg::agg_png(file, width = width, height = map_h + foot_h, background = bg)
  on.exit(grDevices::dev.off())
  graphics::layout(matrix(1:2, ncol = 1), heights = c(map_h, foot_h))
  graphics::par(mar = c(0, 0, 0, 0), bg = bg)
  terra::plot(stretched, col = cols, range = lim, legend = FALSE, axes = FALSE,
              box = FALSE, mar = c(0, 0, 0, 0), maxcell = 1e8)
  terra::plot(shade, col = grDevices::gray.colors(64, start = 0, end = 1, alpha = 0.2),
              legend = FALSE, axes = FALSE, box = FALSE, add = TRUE, maxcell = 1e8)
  terra::plot(terra::vect(water), col = "#d4ecf3", border = NA, add = TRUE)
  graphics::par(mar = c(0, 0, 0, 0))
  graphics::plot.new()
  graphics::plot.window(c(0, 1), c(0, 1))
  cex <- width / 3000
  if (!is.null(title)) graphics::text(0.025, 0.74, title, adj = 0, col = "#e8eef5", cex = 5.2 * cex, font = 2)
  if (!is.null(caption)) graphics::text(0.025, 0.36, caption, adj = c(0, 0.5), col = "#9fb1c8", cex = 2.1 * cex)
  # legend bar on the stretched scale, labelled in metres
  x0 <- 0.66
  x1 <- 0.975
  pos <- function(m) x0 + (signed_stretch(m, gamma) - lim[1]) / diff(lim) * (x1 - x0)
  xb <- seq(x0, x1, length.out = length(cols) + 1)
  graphics::rect(xb[-length(xb)], 0.60, xb[-1], 0.74, col = cols, border = NA)
  ticks <- unique(c(range[1], -2, -1, 0, 1, 2, range[2]))
  ticks <- ticks[ticks >= range[1] & ticks <= range[2]]
  graphics::segments(pos(ticks), 0.58, pos(ticks), 0.60, col = "#9fb1c8")
  graphics::text(pos(ticks), 0.50, ifelse(ticks > 0, sprintf("+%g", ticks), sprintf("%g", ticks)),
                 col = "#9fb1c8", cex = 1.9 * cex)
  graphics::text((x0 + x1) / 2, 0.30, "meter ten opzichte van het waterpeil van de Eem",
                 col = "#9fb1c8", cex = 1.9 * cex)
  invisible(file)
}
