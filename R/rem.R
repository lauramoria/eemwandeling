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
#' Places points every `spacing` metres on the outline of the river polygons
#' (and along river lines, for narrow brooks drawn as lines) and takes, for each
#' point, a low quantile of the terrain within `bank_width` metres. The lowest
#' land right next to the water approximates the water level and is robust
#' against dikes, quays and gaps.
#'
#' @param dtm `SpatRaster` terrain model.
#' @param river `sf` polygons and/or lines of the river and brooks.
#' @param spacing Distance between sample points (m).
#' @param bank_width Search radius around each point (m).
#' @param prob Quantile of the terrain heights within the radius.
#' @param fast If `TRUE`, take the minimum instead of the quantile, from one
#'   focal pass over the raster. Much faster for large areas, a little more
#'   sensitive to single low cells.
#' @return An `sf` point layer with column `z` (m NAP).
#' @export
river_level_points <- function(dtm, river, spacing = 50, bank_width = 20, prob = 0.05, fast = FALSE) {
  geom <- sf::st_geometry(river)
  is_poly <- sf::st_geometry_type(geom) %in% c("POLYGON", "MULTIPOLYGON")
  lines <- list()
  if (any(is_poly)) {
    lines[[1]] <- geom[is_poly] |>
      sf::st_union() |>
      sf::st_cast("MULTILINESTRING") |>
      sf::st_cast("LINESTRING")
  }
  if (any(!is_poly)) {
    lines[[2]] <- sf::st_cast(sf::st_cast(geom[!is_poly], "MULTILINESTRING"), "LINESTRING")
  }
  outline <- do.call(c, unname(lines[lengths(lines) > 0]))
  # points every `spacing` m (and at the original vertices)
  pts <- sf::st_segmentize(outline, spacing) |>
    sf::st_cast("MULTIPOINT") |>
    sf::st_union() |>
    sf::st_cast("POINT") |>
    sf::st_sf(geometry = _)
  if (fast) {
    w <- terra::focalMat(dtm, bank_width, type = "circle")
    w[w > 0] <- 1
    w[w == 0] <- NA
    zone <- terra::vect(sf::st_buffer(sf::st_union(pts), bank_width * 2))
    low <- terra::focal(terra::mask(terra::crop(dtm, zone), zone), w = w, fun = "min", na.rm = TRUE)
    pts$z <- terra::extract(low, terra::vect(pts))[[2]]
  } else {
    zone <- terra::vect(sf::st_buffer(pts, bank_width))
    z <- terra::extract(
      dtm, zone,
      fun = function(v, ...) stats::quantile(v, prob, na.rm = TRUE, names = FALSE)
    )
    pts$z <- z[[2]]
  }
  pts <- pts[is.finite(pts$z), ]
  thin_points(pts, spacing)
}

#' Thin points to at most one per grid cell
#'
#' Keeps the mean position and the median `z` per cell of `spacing` metres.
#' Dense vertices along one brook would otherwise fill all `k` neighbours of
#' the interpolation, which makes the surface jump halfway between brooks.
#'
#' @param pts `sf` points with column `z`.
#' @param spacing Grid cell size (m).
#' @return Thinned `sf` points with column `z`.
#' @export
thin_points <- function(pts, spacing) {
  xy <- sf::st_coordinates(pts)
  key <- paste(floor(xy[, 1] / spacing), floor(xy[, 2] / spacing))
  out <- data.frame(
    x = tapply(xy[, 1], key, mean),
    y = tapply(xy[, 2], key, mean),
    z = tapply(pts$z, key, stats::median)
  )
  sf::st_as_sf(out, coords = c("x", "y"), crs = sf::st_crs(pts))
}

#' Interpolate points to a smooth surface with inverse distance weighting
#'
#' Uses the `k` nearest points per cell on a coarse grid (`coarse_res`), with
#' modified Shepard weights so the surface has no jumps, and resamples the
#' result bilinearly to the template. The river level varies only
#' slowly, so a coarse grid is enough and much faster.
#'
#' @param pts `sf` points with column `z`.
#' @param template `SpatRaster` defining extent and resolution of the output.
#' @param k Number of nearest points.
#' @param power IDW power.
#' @param coarse_res Cell size of the interpolation grid (m).
#' @return A `SpatRaster` with the interpolated surface.
#' @export
idw_surface <- function(pts, template, k = 128, power = 1.5, coarse_res = 50) {
  coarse <- terra::rast(terra::ext(template), resolution = coarse_res, crs = terra::crs(template))
  xy <- sf::st_coordinates(pts)
  cells <- terra::xyFromCell(coarse, seq_len(terra::ncell(coarse)))
  k <- min(k, nrow(xy))
  nn <- FNN::get.knnx(xy, cells, k = k)
  # Modified Shepard weights: they fall to zero at the k-th neighbour, so the
  # surface stays continuous where the set of nearest points changes (plain
  # k-nearest IDW gives straight steps there).
  d <- pmax(nn$nn.dist, 1)
  r <- d[, k] * 1.0001
  w <- (pmax(r - d, 0) / (r * d))^power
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

#' Terrain and relative elevation model of an area
#'
#' Downloads the terrain, samples the water level along the river, fills the
#' gaps and subtracts the interpolated water level. The filled terrain and the
#' water level points are re-used when both files exist; delete them to
#' compute them again.
#'
#' @param bbox_rd Frame `c(xmin, ymin, xmax, ymax)` in RD New metres.
#' @param river `sf` polygons and/or lines of the river and brooks.
#' @param dtm_file,pts_file,rem_file Files for the filled terrain, the water
#'   level points and the result. Downloaded tiles go next to `dtm_file`.
#' @param res Cell size (m).
#' @param tile_m Tile size of the download (m).
#' @param spacing Distance between the water level points (m).
#' @param passes Passes of [fill_gaps()].
#' @param coarse_res Cell size for the interpolation of the water level (m).
#' @param ... Passed to [river_level_points()].
#' @return A list with the `SpatRaster`s `dtm` (filled) and `rem`.
#' @export
make_rem <- function(bbox_rd, river, dtm_file, pts_file, rem_file, res, tile_m = 5000, spacing = 50,
                     passes = 4, coarse_res = 50, ...) {
  tif <- c("COMPRESS=DEFLATE", "PREDICTOR=3")
  if (file.exists(dtm_file) && file.exists(pts_file)) {
    filled <- terra::rast(dtm_file)
    level_pts <- thin_points(sf::st_read(pts_file, quiet = TRUE), spacing)
  } else {
    dtm <- ahn_dtm(bbox_rd, res = res, tile_m = tile_m, dir = dirname(dtm_file))
    dtm <- terra::crop(dtm, terra::ext(bbox_rd[1], bbox_rd[3], bbox_rd[2], bbox_rd[4]))
    level_pts <- river_level_points(dtm, river, spacing = spacing, ...)
    filled <- fill_gaps(dtm, passes = passes)
    terra::writeRaster(filled, dtm_file, overwrite = TRUE, gdal = tif)
    sf::st_write(level_pts, pts_file, delete_dsn = TRUE, quiet = TRUE)
  }
  message("Water level points: ", nrow(level_pts),
          " (z ", paste(round(range(level_pts$z), 2), collapse = " to "), " m NAP)")
  level <- idw_surface(level_pts, filled, k = 128, power = 1.5, coarse_res = coarse_res)
  rem <- relative_elevation(filled, level)
  terra::writeRaster(rem, rem_file, overwrite = TRUE, gdal = tif)
  list(dtm = filled, rem = rem)
}

#' Extend a REM to a wider area with a coarser terrain model
#'
#' The water level points are the same, so the wider part continues the REM
#' without a step. Far from the river the level is that of the nearest points:
#' good enough for a background image, not for reading heights.
#'
#' @param model Result of [make_rem()].
#' @param pts_file Water level points of that model.
#' @param wide_file Terrain model (GeoTIFF, EPSG:28992) of the wider area.
#' @param res Cell size of the result (m).
#' @param spacing,coarse_res See [make_rem()].
#' @return A list with the `SpatRaster`s `dtm` and `rem` of the wider area.
#' @export
widen_rem <- function(model, pts_file, wide_file, res = 10, spacing = 100, coarse_res = 250) {
  wide <- fill_gaps(terra::rast(wide_file), passes = 1)
  pts <- thin_points(sf::st_read(pts_file, quiet = TRUE), spacing)
  rem <- relative_elevation(wide, idw_surface(pts, wide, k = 128, power = 1.5, coarse_res = coarse_res))
  grid <- terra::rast(terra::ext(wide), resolution = res, crs = terra::crs(wide))
  fact <- round(res / terra::res(model$rem)[1])
  join <- function(fine, coarse) {
    fine <- terra::extend(terra::aggregate(fine, fact, mean, na.rm = TRUE), grid)
    inside <- terra::ext(model$rem)
    out <- terra::resample(coarse, grid, method = "bilinear")
    # inside the fine model its gaps (open water) stay open
    frame <- terra::rasterize(terra::as.polygons(inside, crs = terra::crs(grid)), grid)
    terra::ifel(is.na(frame), out, fine)
  }
  list(dtm = join(model$dtm, wide), rem = join(model$rem, rem))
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

#' Local relief: terrain minus its moving average
#'
#' Brings out small patterns (old channels, creeks, levees, parcels and
#' ditches) regardless of the general slope of the land. The moving average
#' is computed on a coarser grid for speed.
#'
#' @param dtm `SpatRaster` terrain model (gaps filled).
#' @param radius Radius of the moving average (m).
#' @param coarse Aggregation factor for the moving average.
#' @return `SpatRaster` with height above the surroundings (m).
#' @export
local_relief <- function(dtm, radius = 250, coarse = 10) {
  co <- terra::aggregate(dtm, coarse, mean, na.rm = TRUE)
  w <- terra::focalMat(co, radius, "circle")
  w[w > 0] <- 1
  smooth <- terra::focal(co, w, fun = "sum", na.rm = TRUE) / terra::focal(!is.na(co), w, fun = "sum")
  out <- dtm - terra::resample(smooth, dtm, method = "bilinear")
  names(out) <- "local_relief"
  out
}

#' Colours for the REM image
#'
#' Styles: `"blauw"`: light at and below the river level, dark higher up
#' (the usual REM look). `"boven-onder"`: land below the river level in earth
#' tones, land above it in blues, white at the river level. `"onder-boven"`:
#' the other way round, low in blues and high in browns. `"patroon"`: dark
#' teal for low, cream for high, for the local relief. `"ahn"`: the colours of
#' the AHN layer of the web map (R/elevation.R), low in blue and high in
#' red-brown, with the river level on light green. Colours are spread over the
#' stretched range so that the river level falls exactly on the middle colour
#' (white in the first three styles).
#'
#' @param range Numeric `c(min, max)` in metres relative to the river.
#' @param gamma Stretch exponent, see [signed_stretch()].
#' @param style `"blauw"`, `"boven-onder"`, `"onder-boven"`, `"patroon"` or `"ahn"`.
#' @param n Number of colours.
#' @return Character vector of `n` hex colours from `range[1]` to `range[2]`.
#' @export
rem_palette <- function(range = c(-4, 6), gamma = 0.5, style = c("boven-onder", "onder-boven", "blauw", "patroon", "ahn"), n = 256) {
  style <- match.arg(style)
  above <- c("#ffffff", "#bfe3ea", "#4fa3c0", "#24557f", "#14213f", "#0b0d1a")
  if (style == "onder-boven") {
    above <- c("#ffffff", "#f8f0de", "#efd9ae", "#d6a76c", "#9c6736", "#5e3519")
  }
  if (style == "patroon") {
    above <- c("#0a9396", "#94d2bd", "#e9d8a6", "#fbf5e6")
  }
  if (style == "ahn") {
    above <- c("#bee196", "#d6e68f", "#ebeb8c", "#f3dc7a", "#facd69", "#f0a050", "#be5046", "#964b50")
  }
  below <- if (style == "ahn") {
    c("#1e4e82", "#4c84a5", "#78b9c8", "#96cdaa", "#bee196")
  } else if (style == "onder-boven") {
    c("#14304f", "#24557f", "#4fa3c0", "#bfe3ea", "#ffffff")
  } else if (style == "patroon") {
    c("#05070d", "#0d1b2a", "#005f73", "#0a9396")
  } else if (style == "blauw") {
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
#' @param legend_label Text under the colour bar.
#' @return `file`, invisibly.
#' @export
render_rem <- function(rem, dtm, water, file, range = c(-4, 6), gamma = 0.5,
                       style = "boven-onder", width = 3000, title = NULL, caption = NULL,
                       legend_label = "meter ten opzichte van het waterpeil van de Eem") {
  fact <- max(1, floor(terra::ncol(rem) / width)) # no more detail than the image can show
  if (fact > 1) {
    rem <- terra::aggregate(rem, fact, mean, na.rm = TRUE)
    dtm <- terra::aggregate(dtm, fact, mean, na.rm = TRUE)
  }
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
  ticks <- if (diff(range) <= 2) pretty(range, 4) else unique(c(range[1], -2, -1, 0, 1, 2, range[2]))
  ticks <- ticks[ticks >= range[1] & ticks <= range[2]]
  graphics::segments(pos(ticks), 0.58, pos(ticks), 0.60, col = "#9fb1c8")
  graphics::text(pos(ticks), 0.50, ifelse(ticks > 0, sprintf("+%g", ticks), sprintf("%g", ticks)),
                 col = "#9fb1c8", cex = 1.9 * cex)
  graphics::text((x0 + x1) / 2, 0.30, legend_label,
                 col = "#9fb1c8", cex = 1.9 * cex)
  invisible(file)
}

#' Colour a REM as an RGBA array with hillshade
#'
#' Turns relative elevation into colours with [rem_palette()] and darkens them
#' with a hillshade. Cells that are NA become transparent. Used for the web map
#' overlay and the river-only image.
#'
#' @param rem `SpatRaster` relative elevation (m).
#' @param shade `SpatRaster` hillshade (0-1) on the same grid, or `NULL`.
#' @param range,gamma,style Colour settings, see [render_rem()].
#' @param alpha Optional `SpatRaster` (0-1) with opacity per cell.
#' @param shade_strength How strongly the hillshade darkens (0-1).
#' @return Numeric array `[rows, cols, 4]` with values 0-1, ready for
#'   [png::writePNG()].
#' @export
rem_rgba <- function(rem, shade = NULL, range = c(-4, 6), gamma = 0.5, style = "boven-onder",
                     alpha = NULL, shade_strength = 0.35) {
  cols <- rem_palette(range, gamma, style)
  lim <- signed_stretch(range, gamma)
  v <- signed_stretch(pmin(pmax(terra::values(rem, mat = FALSE), range[1]), range[2]), gamma)
  idx <- pmin(length(cols), pmax(1, 1 + floor((v - lim[1]) / diff(lim) * length(cols))))
  rgb <- t(grDevices::col2rgb(cols))[idx, , drop = FALSE] / 255
  if (!is.null(shade)) {
    s <- terra::values(shade, mat = FALSE)
    s[is.na(s)] <- 1
    rgb <- rgb * (1 - shade_strength + shade_strength * s)
  }
  a <- if (is.null(alpha)) rep(1, length(v)) else terra::values(alpha, mat = FALSE)
  a[is.na(v) | is.na(a)] <- 0
  rgb[is.na(rgb)] <- 0
  nr <- terra::nrow(rem)
  nc <- terra::ncol(rem)
  out <- array(0, c(nr, nc, 4))
  for (i in 1:3) out[, , i] <- matrix(rgb[, i], nr, nc, byrow = TRUE)
  out[, , 4] <- matrix(a, nr, nc, byrow = TRUE)
  out
}

#' Hillshade (0-1) from a terrain model
#'
#' @param dtm `SpatRaster` terrain model.
#' @param exaggeration Vertical exaggeration.
#' @return `SpatRaster` with values 0-1.
#' @export
hillshade <- function(dtm, exaggeration = 3) {
  slope <- terra::terrain(dtm * exaggeration, "slope", unit = "radians")
  aspect <- terra::terrain(dtm * exaggeration, "aspect", unit = "radians")
  terra::shade(slope, aspect, angle = 40, direction = 315, normalize = FALSE)
}

#' Turn polygons and lines into one terra vector of lines
#'
#' `terra::vect()` cannot hold polygons and lines together. Polygons become
#' their outline, which is enough for distances to the water.
#'
#' @param x `sf` with polygons and/or lines.
#' @param crs Target CRS.
#' @return A `SpatVector` of lines.
#' @export
as_line_vect <- function(x, crs = sf::st_crs(x)) {
  g <- sf::st_transform(sf::st_geometry(x), crs)
  is_poly <- sf::st_geometry_type(g) %in% c("POLYGON", "MULTIPOLYGON")
  g[is_poly] <- sf::st_cast(sf::st_boundary(g[is_poly]), "MULTILINESTRING")
  g <- sf::st_cast(g, "MULTILINESTRING")
  terra::vect(g)
}

#' Write a REM overlay for the Leaflet web map
#'
#' Projects the REM to Web Mercator at `res` metres, colours it, makes open
#' water transparent (the map draws its own water) and writes a PNG plus a
#' small JSON with the lat/lon bounds that `L.imageOverlay` needs.
#'
#' @param rem `SpatRaster` relative elevation (m), EPSG:28992.
#' @param dtm `SpatRaster` filled terrain on the same grid, for the hillshade.
#' @param water `sf` water polygons, made transparent; `NULL` keeps all.
#' @param png_file,json_file Output paths.
#' @param res Cell size in Web Mercator metres.
#' @param fade Distances to the river (real metres) between which the layer
#'   fades out, so it ends softly instead of in a hard rectangle; `NULL` keeps
#'   the full frame.
#' @param edge Width (m) of the soft edge along the frame, or `NULL`. For a layer
#'   that serves as the background of the whole map; use with `fade = NULL`.
#' @param water_col Colour of cells without terrain (open water); `NULL` leaves
#'   them transparent.
#' @param range,gamma,style Colour settings, see [rem_rgba()]; also used for
#'   the legend (a CSS gradient and tick positions) written to `json_file`.
#' @return The bounds as `list(list(south, west), list(north, east))`, invisibly.
#' @export
rem_web_overlay <- function(rem, dtm, water, png_file, json_file, res = 10, fade = c(1500, 3000),
                            range = c(-4, 6), gamma = 0.5, style = "boven-onder", edge = NULL, water_col = NULL) {
  shade <- hillshade(terra::aggregate(dtm, fact = max(1, round(res / terra::res(dtm)[1] / 2)), fun = "mean", na.rm = TRUE))
  template <- terra::project(terra::rast(rem), "EPSG:3857", res = res)
  rem_m <- terra::project(rem, template, method = "average")
  shade_m <- terra::project(shade, template, method = "bilinear")
  if (!is.null(water)) {
    wt <- sf::st_transform(water, 3857)
    is_poly <- sf::st_geometry_type(wt) %in% c("POLYGON", "MULTIPOLYGON")
    if (any(is_poly)) {
      w <- terra::rasterize(terra::vect(wt[is_poly, ]), template, touches = FALSE)
      rem_m[!is.na(w)] <- NA
    }
  }
  alpha <- NULL
  if (!is.null(fade) && !is.null(water)) {
    lat <- mean(sf::st_bbox(sf::st_transform(water, 4326))[c(2, 4)])
    merc <- 1 / cos(lat * pi / 180) # Web Mercator metres per real metre
    coarse <- terra::aggregate(terra::rast(template), 5)
    dist <- terra::distance(coarse, as_line_vect(water, 3857), rasterize = TRUE) / merc
    dist <- terra::resample(dist, template, method = "bilinear")
    x <- terra::clamp((fade[2] - dist) / diff(fade), 0, 1)
    alpha <- x * x * (3 - 2 * x)
  }
  if (!is.null(edge)) {
    # distance to the frame, measured in the field
    e <- as.vector(terra::ext(rem))
    d <- terra::rast(terra::ext(rem), resolution = 100, crs = terra::crs(rem))
    xy <- terra::crds(d)
    terra::values(d) <- pmin(xy[, 1] - e[1], e[2] - xy[, 1], xy[, 2] - e[3], e[4] - xy[, 2])
    x <- terra::clamp(terra::project(d, template) / edge, 0, 1)
    alpha <- x * x * (3 - 2 * x)
  }
  img <- rem_rgba(rem_m, shade_m, range, gamma, style, alpha = alpha)
  if (!is.null(water_col)) {
    gap <- matrix(is.na(terra::values(rem_m, mat = FALSE)), nrow(img), ncol(img), byrow = TRUE)
    a <- if (is.null(alpha)) array(1, dim(gap)) else matrix(terra::values(alpha, mat = FALSE), nrow(img), ncol(img), byrow = TRUE)
    a[is.na(a)] <- 0
    fill <- c(grDevices::col2rgb(water_col) / 255)
    for (i in 1:3) img[, , i][gap] <- fill[i]
    img[, , 4][gap] <- a[gap]
  }
  png::writePNG(img, png_file)
  e <- unname(as.vector(terra::ext(template))) # xmin, xmax, ymin, ymax
  corners <- sf::st_transform(sf::st_sfc(sf::st_point(e[c(1, 3)]), sf::st_point(e[c(2, 4)]), crs = 3857), 4326)
  ll <- sf::st_coordinates(corners)
  bounds <- list(list(round(ll[1, 2], 6), round(ll[1, 1], 6)), list(round(ll[2, 2], 6), round(ll[2, 1], 6)))
  writeLines(jsonlite::toJSON(
    list(bounds = bounds, legend = rem_legend(range, gamma, style)),
    auto_unbox = TRUE
  ), json_file)
  invisible(bounds)
}

#' Legend for the web map: CSS gradient and tick positions
#'
#' @param range,gamma,style Colour settings, see [rem_palette()].
#' @param n Number of colour stops.
#' @return A list with `gradient` (CSS `linear-gradient`) and `ticks`
#'   (data frame with `label` and `pct`, the position in percent).
#' @export
rem_legend <- function(range = c(-4, 6), gamma = 0.5, style = "boven-onder", n = 12) {
  cols <- rem_palette(range, gamma, style, n = n)
  pct <- round(seq(0, 100, length.out = n), 1)
  lim <- signed_stretch(range, gamma)
  ticks <- unique(c(range[1], -2, 0, 2, range[2]))
  ticks <- ticks[ticks >= range[1] & ticks <= range[2]]
  list(
    gradient = paste0("linear-gradient(90deg,", paste0(cols, " ", pct, "%", collapse = ","), ")"),
    ticks = data.frame(
      label = ifelse(ticks > 0, sprintf("+%g", ticks), sprintf("%g", ticks)),
      pct = round((signed_stretch(ticks, gamma) - lim[1]) / diff(lim) * 100, 1)
    )
  )
}

#' Render a river-only REM: the valley floor glows, the land fades to dark
#'
#' Keeps the cells that lie low relative to the river and close to it, and
#' fades the rest into a dark background, in the style of REM prints of river
#' valleys. Opacity falls off with height above the river (`max_height`) and
#' with distance to the river (`max_dist`).
#'
#' @param rem `SpatRaster` relative elevation (m).
#' @param dtm `SpatRaster` filled terrain on the same grid.
#' @param river `sf` river polygons (to measure the distance).
#' @param water `sf` water polygons to draw on top, or `NULL`.
#' @param file Output PNG.
#' @param max_height Height above the river (m) where the land is fully faded.
#' @param max_depth Depth below the river (m) where low polders are fully faded.
#' @param max_dist Distance from the river (m) where the land is fully faded.
#' @param margin Margin around the faded corridor when cropping the image (m).
#' @param range,gamma,style Colour settings, see [render_rem()].
#' @param width Image width in pixels.
#' @param title,caption Footer text.
#' @param bg Background colour.
#' @return `file`, invisibly.
#' @export
render_river_rem <- function(rem, dtm, river, water, file, max_height = 2, max_depth = 3,
                             max_dist = 800, margin = 400,
                             range = c(-4, 4), gamma = 0.5, style = "boven-onder", width = 3000,
                             title = NULL, caption = NULL, bg = "#0b0d1a") {
  frame <- terra::ext(terra::vect(sf::st_buffer(sf::st_union(river), max_dist + margin)))
  rem <- terra::crop(rem, frame)
  dtm <- terra::crop(dtm, frame)
  fact <- max(1, ceiling(terra::ncol(rem) / width))
  rem_s <- if (fact > 1) terra::aggregate(rem, fact, mean, na.rm = TRUE) else rem
  dtm_s <- if (fact > 1) terra::aggregate(dtm, fact, mean, na.rm = TRUE) else dtm
  coarse <- terra::aggregate(rem_s, max(1, round(20 / terra::res(rem_s)[1])))
  dist <- terra::distance(coarse, as_line_vect(river), rasterize = TRUE)
  dist <- terra::resample(dist, rem_s, method = "bilinear")
  smooth <- function(x) x * x * (3 - 2 * x) # smoothstep
  a_h <- smooth(terra::clamp((max_height - rem_s) / max_height, 0, 1)) *
    smooth(terra::clamp((max_depth + rem_s) / max_depth, 0, 1))
  a_d <- smooth(terra::clamp(1 - dist / max_dist, 0, 1))
  alpha <- a_h * a_d
  rgba <- rem_rgba(rem_s, hillshade(dtm_s), range, gamma, style, alpha = alpha, shade_strength = 0.4)
  e <- unname(as.vector(terra::ext(rem_s))) # xmin, xmax, ymin, ymax
  rm(rem_s, dtm_s, alpha, a_h, a_d, dist)
  bgc <- grDevices::col2rgb(bg)[, 1] / 255
  img <- array(0, c(dim(rgba)[1:2], 3))
  for (i in 1:3) img[, , i] <- rgba[, , i] * rgba[, , 4] + bgc[i] * (1 - rgba[, , 4])
  rm(rgba)
  gc()
  map_h <- dim(img)[1]
  map_w <- dim(img)[2]
  foot_h <- round(map_w * 0.12)
  ragg::agg_png(file, width = map_w, height = map_h + foot_h, background = bg)
  on.exit(grDevices::dev.off())
  graphics::par(mar = c(0, 0, 0, 0), bg = bg)
  graphics::plot.new()
  graphics::plot.window(c(0, map_w), c(-foot_h, map_h), xaxs = "i", yaxs = "i")
  graphics::rasterImage(img, 0, 0, map_w, map_h, interpolate = FALSE)
  if (!is.null(water)) {
    bb <- sf::st_bbox(c(xmin = e[1], ymin = e[3], xmax = e[2], ymax = e[4]), crs = sf::st_crs(water))
    w <- sf::st_geometry(sf::st_crop(sf::st_make_valid(water), bb))
    w <- (w - c(e[1], e[3])) * c(map_w / (e[2] - e[1]), map_h / (e[4] - e[3]))
    for (g in w) {
      if (inherits(g, c("LINESTRING", "MULTILINESTRING"))) {
        plot(sf::st_sfc(g), col = "#d4ecf3", lwd = 1.6 * map_w / 3000, add = TRUE)
      } else {
        plot(sf::st_sfc(g), col = "#d4ecf3", border = NA, add = TRUE)
      }
    }
  }
  cex <- map_w / 3000
  if (!is.null(title)) graphics::text(0.025 * map_w, -0.26 * foot_h, title, adj = 0, col = "#e8eef5", cex = 5.2 * cex, font = 2)
  if (!is.null(caption)) graphics::text(0.025 * map_w, -0.64 * foot_h, caption, adj = c(0, 0.5), col = "#9fb1c8", cex = 2.1 * cex)
  invisible(file)
}
