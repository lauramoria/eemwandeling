# Step 15: AHN elevation map for the web map, in the familiar AHN colours.
#
# The ground level (m NAP) from the AHN DTM at `cfg$ahn_res` metres, coloured
# like the AHN viewer: blue is low (polders by the Eemmeer), through green and
# yellow to red-brown on the Veluwe and the Utrechtse Heuvelrug. A light
# hillshade gives relief. Gaps (open water, large buildings) stay transparent,
# so the background map shows through. Optional layer of the web map, off by
# default, under "Maaiveldhoogte en waterpeilen".
#
# Inputs : output/Eemwandeling_AHN_hoogte_25m_RD.tif (step 04) or
#          data/raw/ahn_dtm_25m_rd.tif (step 01)
# Outputs: web/ahn_kaart.webp + web/ahn_kaart.json (bounds and legend),
#          embedded by step 08.

#' Classic AHN colour ramp
#'
#' Break points in m NAP with their colours. The steps are narrow at the low
#' end, where the valley differs by decimetres, and wide on the push moraines.
#'
#' @return A tibble with `z` (m NAP) and `colour` (hex).
#' @export
ahn_ramp <- function() {
  tibble::tribble(
    ~z, ~colour,
    -4, "#0b2a6f",
    -1, "#1f5fbf",
    0, "#3a8fd6",
    1, "#5dbfe0",
    2, "#6ccf9f",
    4, "#9fd36a",
    7, "#dde35a",
    12, "#f6c445",
    20, "#f0902e",
    32, "#d65227",
    50, "#a8311e",
    80, "#74241a",
    110, "#4f1b14"
  )
}

#' Colour ground levels with the AHN ramp
#'
#' Piecewise linear between the break points of [ahn_ramp()], clamped at
#' both ends.
#'
#' @param z Numeric vector, m NAP. `NA` stays `NA`.
#' @param ramp Colour ramp, see [ahn_ramp()].
#' @return A numeric matrix with columns r, g, b in 0-1, one row per value.
#' @export
ahn_colours <- function(z, ramp = ahn_ramp()) {
  rgb <- grDevices::col2rgb(ramp$colour) / 255
  zc <- pmin(pmax(z, min(ramp$z)), max(ramp$z))
  out <- vapply(1:3, \(i) stats::approx(ramp$z, rgb[i, ], xout = zc)$y, numeric(length(z)))
  matrix(out, ncol = 3, dimnames = list(NULL, c("r", "g", "b")))
}

#' Legend for the web map: CSS gradient and tick positions
#'
#' The break points are spread evenly over the bar, as in the AHN viewer, so
#' the ticks are not to scale.
#'
#' @param ramp Colour ramp, see [ahn_ramp()].
#' @param ticks Break points to label.
#' @return A list with `gradient` (CSS `linear-gradient`) and `ticks`
#'   (data frame with `label` and `pct`).
#' @export
ahn_legend <- function(ramp = ahn_ramp(), ticks = c(-4, 0, 4, 12, 32, 80)) {
  pct <- round(seq(0, 100, length.out = nrow(ramp)), 1)
  list(
    gradient = paste0("linear-gradient(90deg,", paste0(ramp$colour, " ", pct, "%", collapse = ","), ")"),
    ticks = data.frame(
      label = ifelse(ticks > 0, sprintf("+%g", ticks), sprintf("%g", ticks)),
      pct = pct[match(ticks, ramp$z)]
    )
  )
}

#' Fill small gaps in a DTM
#'
#' Ditches, roads and buildings have no ground points in the AHN DTM. Gaps of
#' a few cells are filled with the mean of their neighbours; larger gaps
#' (lakes, the Eemmeer) stay empty.
#'
#' @param dtm `SpatRaster` with the ground level.
#' @param passes Number of 3 x 3 passes; each closes about one cell inwards.
#' @return The filled `SpatRaster`.
#' @export
fill_small_gaps <- function(dtm, passes = 2) {
  for (i in seq_len(passes)) {
    dtm <- terra::focal(dtm, w = 3, fun = "mean", na.policy = "only", na.rm = TRUE)
  }
  dtm
}

#' Render the AHN elevation map for the web map
#'
#' @param dtm `SpatRaster` with the ground level in m NAP (any CRS).
#' @param png_file Output PNG (RGBA, Web Mercator).
#' @param json_file Output JSON with `bounds` (lat/lon) and `legend`.
#' @param res Cell size in Web Mercator metres.
#' @param shade_strength Share of the colour darkened by the hillshade, 0-1.
#' @return The bounds, invisibly.
#' @export
ahn_web_overlay <- function(dtm, png_file, json_file, res = 30, shade_strength = 0.35) {
  dtm <- fill_small_gaps(dtm)
  template <- terra::project(terra::rast(dtm), "EPSG:3857", res = res)
  z <- terra::project(dtm, template, method = "average")
  shade <- terra::project(hillshade(dtm, exaggeration = 4), template, method = "bilinear")

  zv <- terra::values(z, mat = FALSE)
  sv <- terra::values(shade, mat = FALSE)
  sv[is.na(sv)] <- stats::median(sv, na.rm = TRUE)
  # 1 on flat land, darker on slopes facing away from the light
  light <- 1 - shade_strength * (1 - pmin(pmax(sv / stats::quantile(sv, 0.9, na.rm = TRUE), 0), 1))
  col <- ahn_colours(zv) * light

  nr <- terra::nrow(template)
  nc <- terra::ncol(template)
  img <- array(0, c(nr, nc, 4))
  for (i in 1:3) img[, , i] <- matrix(col[, i], nr, nc, byrow = TRUE)
  img[, , 4] <- matrix(as.numeric(!is.na(zv)), nr, nc, byrow = TRUE)
  img[is.na(img)] <- 0
  png::writePNG(img, png_file)

  e <- unname(as.vector(terra::ext(template))) # xmin, xmax, ymin, ymax
  corners <- sf::st_transform(sf::st_sfc(sf::st_point(e[c(1, 3)]), sf::st_point(e[c(2, 4)]), crs = 3857), 4326)
  ll <- sf::st_coordinates(corners)
  bounds <- list(list(round(ll[1, 2], 6), round(ll[1, 1], 6)), list(round(ll[2, 2], 6), round(ll[2, 1], 6)))
  writeLines(jsonlite::toJSON(list(bounds = bounds, legend = ahn_legend()), auto_unbox = TRUE), json_file)
  invisible(bounds)
}
