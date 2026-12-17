# Step 10: Relative Elevation Model (REM) of the lower Eem, Amersfoort to Eemmeer.
#
# Downloads AHN (DTM, 2 m) and TOP10NL water polygons from PDOK, interpolates
# the river level from the banks of the Eem, subtracts it from the terrain and
# renders images. Outputs go to output/rem/ (GeoTIFF + PNG). Step 11 does the
# same for the whole Eem system including the brooks, at 5 m.
#
# Run from the repository root: Rscript scripts/10_rem_eem.R
# Needs R packages: terra, sf, httr2, jsonlite, dplyr, FNN, ragg, png.

source("R/rem.R")

out_dir <- "output/rem"
raw_dir <- "data/raw/ahn_2m"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

res <- 2 # metres
search_bbox <- c(5.25, 52.14, 5.42, 52.32) # lon/lat around the lower Eem

# River: all TOP10NL water polygons named "Eem"
eem <- pdok_features("waterdeel_vlak", search_bbox, names = "Eem")
message("Eem polygons: ", nrow(eem))

# Frame: the river plus 3 km either side, rounded to 100 m
bb <- sf::st_bbox(sf::st_buffer(eem, 3000))
bbox_rd <- unname(c(floor(bb[1:2] / 100) * 100, ceiling(bb[3:4] / 100) * 100))
message("Frame (RD): ", paste(bbox_rd, collapse = ", "))

# All named and unnamed water polygons in the frame, to draw on top
frame_wgs84 <- sf::st_bbox(sf::st_transform(sf::st_as_sfc(sf::st_bbox(
  c(xmin = bbox_rd[1], ymin = bbox_rd[2], xmax = bbox_rd[3], ymax = bbox_rd[4]),
  crs = sf::st_crs(28992)
)), 4326))
water <- pdok_features("waterdeel_vlak", as.numeric(frame_wgs84))
water <- sf::st_crop(water, sf::st_bbox(c(
  xmin = bbox_rd[1], ymin = bbox_rd[2], xmax = bbox_rd[3], ymax = bbox_rd[4]
), crs = sf::st_crs(28992)))

rem_file <- file.path(out_dir, "eem_rem_2m.tif")
dtm_file <- file.path(raw_dir, "ahn_dtm_2m_filled.tif")

pts_file <- file.path(out_dir, "eem_rem_waterpeilpunten.gpkg")

if (file.exists(dtm_file) && file.exists(pts_file)) {
  # Re-use the terrain and the water level points; delete them to recompute
  dtm_filled <- terra::rast(dtm_file)
  level_pts <- thin_points(sf::st_read(pts_file, quiet = TRUE), 50)
} else {
  dtm <- ahn_dtm(bbox_rd, res = res, dir = raw_dir)
  dtm <- terra::crop(dtm, terra::ext(bbox_rd[1], bbox_rd[3], bbox_rd[2], bbox_rd[4]))
  level_pts <- river_level_points(dtm, eem, spacing = 50, bank_width = 20, prob = 0.05)
  dtm_filled <- fill_gaps(dtm, passes = 4)
  rm(dtm)
  terra::writeRaster(dtm_filled, dtm_file, overwrite = TRUE, gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  sf::st_write(level_pts, pts_file, delete_dsn = TRUE, quiet = TRUE)
}
message("Water level points: ", nrow(level_pts),
        " (z ", paste(round(range(level_pts$z), 2), collapse = " to "), " m NAP)")
level <- idw_surface(level_pts, dtm_filled, k = 128, power = 1.5, coarse_res = 50)
rem <- relative_elevation(dtm_filled, level)
rm(level)
terra::writeRaster(rem, rem_file, overwrite = TRUE, gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))

caption <- paste0(
  "Relatief hoogtemodel: maaiveld ten opzichte van het waterpeil van de Eem (benaderd via de laagste oever).\n",
  "Bronnen: AHN dtm 0,5 m via PDOK, herbemonsterd naar 2 m (CC0); TOP10NL waterdelen, Kadaster (CC BY 4.0)."
)
for (style in c("boven-onder", "blauw")) {
  png_file <- file.path(out_dir, sprintf("eem_rem_%s.png", style))
  if (file.exists(png_file)) next # delete the PNG to render it again
  render_rem(
    rem, dtm_filled, water,
    file = png_file,
    range = c(-4, 6), gamma = 0.5, style = style, width = 3000,
    title = "De Eem, van Amersfoort tot het Eemmeer",
    caption = caption
  )
}

# Patterns: local relief (terrain minus its 250 m moving average) shows old
# channels, creeks, levees and the parcel and ditch pattern
png_file <- file.path(out_dir, "eem_patroon.png")
if (!file.exists(png_file)) {
  dtm_4m <- terra::aggregate(dtm_filled, 2, mean, na.rm = TRUE) # 4 m is enough for the image and saves memory
  render_rem(
    local_relief(dtm_4m, radius = 250, coarse = 5), dtm_4m, water, file = png_file,
    range = c(-0.8, 0.8), gamma = 1, style = "patroon", width = 3000,
    title = "De Eem, van Amersfoort tot het Eemmeer",
    caption = paste0(
      "Lokaal reli\u00ebf: maaiveld ten opzichte van het gemiddelde in een straal van 250 m.\n",
      "Bronnen: AHN4 dtm 0,5 m via PDOK, herbemonsterd naar 2 m (CC0); TOP10NL waterdelen, Kadaster (CC BY 4.0)."
    ),
    legend_label = "meter ten opzichte van de omgeving (250 m)"
  )
  rm(dtm_4m)
  gc()
}

# River only: the valley floor near the Eem, the rest fades to dark
render_river_rem(
  rem, dtm_filled, eem, eem,
  file = file.path(out_dir, "eem_rem_rivier.png"),
  max_height = 2, max_depth = 3, max_dist = 800, width = 3000,
  title = "De Eem, van Amersfoort tot het Eemmeer",
  caption = paste0(
    "Relatief hoogtemodel van het rivierdal: alleen wat laag en dicht bij de Eem ligt, de rest vervaagt.\n",
    "Bronnen: AHN4 dtm 0,5 m via PDOK, herbemonsterd naar 2 m (CC0); TOP10NL waterdelen, Kadaster (CC BY 4.0)."
  )
)

# The web map layer is made in step 11 (Eem plus brooks).
message("Done: ", out_dir)
