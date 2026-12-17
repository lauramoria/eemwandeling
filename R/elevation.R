# Step 04: elevation layers and longitudinal profiles.
#
# - Fills gaps in the AHN DTM (water surfaces have no data), with GDAL's
#   FillNodata algorithm (via {gdalraster}, as rasterio.fill in the Python version).
# - Colour relief with hillshade, strongest within `cfg$corridor_m` of the
#   Eem-system waterways (the valley floor), lighter elsewhere
#   (`cfg$outside_opacity`; Utrechtse Heuvelrug, Veluwe).
# - Profile of the ground level along each route (lower quartile in a 125 m
#   window, to skip dikes and bridges).
#
# Outputs: output/Eemwandeling_AHN_hoogte_25m_RD.tif (float, m NAP),
#          output/Eemwandeling_hoogte_beekdal_RD.tif (RGBA),
#          output/Eemwandeling_lengteprofielen.csv

# colour ramp tuned to the valley: m NAP -> RGB
relief_ramp <- tribble(
  ~z, ~r, ~g, ~b,
  -4.5, 30, 78, 130,
  -2.0, 70, 135, 185,
  -0.5, 120, 185, 200,
  0.5, 150, 205, 170,
  2.0, 190, 225, 150,
  4.0, 235, 235, 140,
  6.0, 250, 205, 105,
  8.0, 240, 160, 80,
  10.0, 225, 115, 70,
  13.0, 190, 80, 70,
  18.0, 150, 75, 80,
  35.0, 125, 95, 105
)

#' Gaussian filter of a matrix
#'
#' Same as `scipy.ndimage.gaussian_filter(x, sigma)` with its defaults
#' (mode "reflect", kernel truncated at 4 sigma): a separable convolution,
#' rows then columns, with the edge mirrored including the edge cell.
#'
#' @param x Numeric matrix.
#' @param sigma Standard deviation in cells.
#' @return Filtered matrix of the same size.
gaussian_filter <- function(x, sigma) {
  r <- as.integer(4 * sigma + 0.5)
  k <- exp(-0.5 * ((-r):r)^2 / sigma^2)
  k <- k / sum(k)
  smooth_cols <- function(m) {
    # filter along the first dimension (down each column)
    n <- nrow(m)
    idx <- c(rev(seq_len(r)), seq_len(n), n + 1 - seq_len(r))
    idx <- pmin(pmax(idx, 1), n) # rows beyond twice the size do not occur for r << n
    p <- m[idx, , drop = FALSE]
    out <- matrix(0, n, ncol(m))
    for (j in seq_along(k)) out <- out + k[j] * p[j:(j + n - 1), , drop = FALSE]
    out
  }
  t(smooth_cols(t(smooth_cols(x))))
}

#' Gradient of a matrix, like `numpy.gradient(z, spacing)`
#'
#' Central differences inside, one-sided differences at the edges.
#'
#' @param z Numeric matrix.
#' @param h Cell size.
#' @return A list with `dy` (along rows, i.e. downwards) and `dx` (along columns).
np_gradient <- function(z, h) {
  d1 <- function(m) {
    n <- nrow(m)
    g <- matrix(0, n, ncol(m))
    g[2:(n - 1), ] <- (m[3:n, ] - m[1:(n - 2), ]) / (2 * h)
    g[1, ] <- (m[2, ] - m[1, ]) / h
    g[n, ] <- (m[n, ] - m[n - 1, ]) / h
    g
  }
  list(dy = d1(z), dx = t(d1(t(z))))
}

#' Fill the gaps in the AHN with GDAL FillNodata
#'
#' Cells that stay empty (further than `max_dist` cells from data) become 0,
#' as in the Python version.
#'
#' @param src Path of the AHN GeoTIFF.
#' @param max_dist Maximum search distance in cells.
#' @param smoothing Number of 3x3 smoothing passes over the filled cells.
#' @return A terra SpatRaster (in memory) with the filled terrain.
fill_ahn <- function(src, max_dist = 400, smoothing = 2L) {
  tmp <- tempfile(fileext = ".tif")
  r <- terra::rast(src)
  v <- terra::values(r, mat = FALSE)
  v[!is.na(v) & (v > 1e30 | v < -50)] <- NA
  terra::values(r) <- v
  terra::writeRaster(r, tmp, datatype = "FLT4S", NAflag = -9999, overwrite = TRUE)
  gdalraster::fillNodata(tmp, band = 1, max_dist = max_dist, smooth_iterations = smoothing, quiet = TRUE)
  out <- terra::rast(tmp)
  out <- terra::ifel(is.na(out), 0, out)
  out
}

#' Colour relief with hillshade as an RGB array
#'
#' @param z Matrix of heights (m NAP).
#' @param res Cell size (m).
#' @return Array rows x cols x 3 (doubles, not clipped).
relief_rgb <- function(z, res) {
  zs <- gaussian_filter(z, 1.0)
  g <- np_gradient(zs, res)
  slope <- atan(4.0 * sqrt(g$dx^2 + g$dy^2))
  aspect <- atan2(-g$dx, g$dy)
  alt <- 40 * pi / 180
  az <- 315 * pi / 180
  hs <- pmin(pmax(sin(alt) * cos(slope) + cos(alt) * sin(slope) * cos(az - aspect), 0), 1)
  shade <- pmin(pmax(1 + 1.1 * (hs - sin(alt)), 0.45), 1.2)
  out <- array(0, c(dim(z), 3))
  for (i in 1:3) {
    out[, , i] <- approx(relief_ramp$z, relief_ramp[[i + 1]], xout = z, rule = 2)$y * shade
  }
  out
}

#' Heights along each route, every 50 m
#'
#' The lower quartile of a 5 x 5 cell window (125 m), then a running median
#' over 11 points (550 m), skips dikes, bridges and viaducts.
#'
#' @param routes sf of routes with columns `route` and `profiel`.
#' @param z Matrix of heights.
#' @param ext Extent of `z` (`c(xmin, xmax, ymin, ymax)`).
#' @param res Cell size.
#' @return Tibble with columns `route`, `profiel`, `km`, `maaiveld_m_nap`.
route_profiles <- function(routes, z, ext, res) {
  running_median <- \(x, half = 5) map_dbl(seq_along(x), \(i) median(x[max(1, i - half):min(length(x), i + half)]))
  map(seq_len(nrow(routes)), \(k) {
    line <- st_geometry(routes)[k]
    d <- arange(0, as.numeric(st_length(line)), 50)
    xy <- st_coordinates(st_line_interpolate(rep(line, length(d)), d))
    row <- floor((ext[4] - xy[, "Y"]) / res) + 1
    col <- floor((xy[, "X"] - ext[1]) / res) + 1
    raw <- map2_dbl(row, col, \(r, c) {
      w <- z[max(r - 2, 1):min(r + 2, nrow(z)), max(c - 2, 1):min(c + 2, ncol(z))]
      unname(quantile(w, 0.25, type = 7))
    })
    tibble(
      route = routes$route[k], profiel = routes$profiel[k], km = round(d / 1000, 2),
      maaiveld_m_nap = round(running_median(raw), 2)
    )
  }) |>
    bind_rows()
}

#' Step 04: elevation layers and longitudinal profiles
#'
#' @param cfg Settings from [eem_config()].
#' @return The profiles table, invisibly.
step_elevation <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  filled <- fill_ahn(file.path(cfg$raw, sprintf("ahn_dtm_%dm_rd.tif", cfg$ahn_res)))
  terra::writeRaster(
    filled, file.path(cfg$out, "Eemwandeling_AHN_hoogte_25m_RD.tif"),
    datatype = "FLT4S", NAflag = -9999, gdal = "COMPRESS=DEFLATE", overwrite = TRUE
  )
  z <- terra::as.matrix(filled, wide = TRUE)
  rgb <- relief_rgb(z, cfg$ahn_res)

  # corridor mask: within cfg$corridor_m of the Eem system (soft edge)
  gp <- file.path(cfg$work, "lagen.gpkg")
  water <- bind_rows(
    read_layer(gp, "eem_systeem_lijn") |> select(naam),
    read_layer(gp, "eem_systeem_vlak") |> select(naam)
  ) |>
    filter(!naam %in% cfg$water_excluded)
  zone <- terra::vect(st_buffer(water, cfg$corridor_m, nQuadSegs = 16))
  m <- terra::rasterize(zone, filled, field = 1, background = 0, touches = FALSE)
  inside <- pmin(pmax(gaussian_filter(terra::as.matrix(m, wide = TRUE), 3) * 1.2, 0), 1)
  alpha <- (cfg$outside_opacity + (1 - cfg$outside_opacity) * inside) * 235

  bands <- c(
    map(1:3, \(i) pmin(pmax(rgb[, , i], 0), 255)),
    list(alpha)
  ) |>
    map(\(b) {
      out <- terra::rast(filled)
      terra::values(out) <- as.vector(t(trunc(b)))
      out
    }) |>
    terra::rast()
  terra::writeRaster(
    bands, file.path(cfg$out, "Eemwandeling_hoogte_beekdal_RD.tif"),
    datatype = "INT1U", NAflag = NA, gdal = c("COMPRESS=DEFLATE", "PHOTOMETRIC=RGB", "ALPHA=YES"), overwrite = TRUE
  )
  # every byte value is a colour: no nodata value on the bands
  ds <- new(gdalraster::GDALRaster, file.path(cfg$out, "Eemwandeling_hoogte_beekdal_RD.tif"), read_only = FALSE)
  for (b in 1:4) ds$deleteNoDataValue(b)
  ds$close()

  routes <- read_layer(file.path(cfg$work, "routes.gpkg"), "routes")
  ext <- as.vector(terra::ext(filled))
  prof <- route_profiles(routes, z, ext, cfg$ahn_res)
  write_table(prof, file.path(cfg$out, "Eemwandeling_lengteprofielen.csv"))
  prof |>
    group_by(route, profiel) |>
    summarise(first = first(maaiveld_m_nap), last = last(maaiveld_m_nap), max = max(maaiveld_m_nap), .groups = "drop") |>
    print()
  invisible(prof)
}
