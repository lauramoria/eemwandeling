# Step 11: Relative Elevation Model (REM) of the whole Eem system: the Eem plus
# the brooks of the Gelderse Vallei (Lunterse Beek, Valkse Beken, Barneveldse
# Beek, Woudenbergse Grift, Heiligenbergerbeek, Valleikanaal, ...).
#
# Same method as step 10, at 5 m: the water level is sampled along all
# waterways of the Eem system (TOP10NL lines and polygons, names as in
# EEM_SYSTEEM in scripts/config.py), interpolated with IDW and subtracted from
# AHN. Writes output/rem/eemsysteem_* and the optional web map layer
# web/rem.webp + web/rem.json (used by steps 07/08).
#
# Run from the repository root: Rscript scripts/11_rem_eemsysteem.R
# Needs R packages: terra, sf, httr2, jsonlite, dplyr, FNN, ragg, png;
# Python with Pillow for the webp.

source("R/rem.R")

out_dir <- "output/rem"
raw_dir <- "data/raw/ahn_5m"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
res <- 5 # metres

# Keep in sync with EEM_SYSTEEM in scripts/config.py (TOP10NL names)
eem_systeem <- c(
  "Eem", "Valleikanaal", "Valleikanaal|Bisschop Davidsgrift", "Woudenbergsche Grift",
  "Heiligenbergerbeek", "Lunterse Beek", "Barneveldsche Beek", "Kleine Barneveldsche Beek",
  "Esvelderbeek", "Hoevelakensche Beek", "Groote Valksche Beek", "Kleine Valksche Beek",
  "Valksche Beek", "Moorsterbeek", "Modderbeek", "Zijdewetering", "Nederwoudsche Beek",
  "Heigraaf", "Eemnesservaart"
)
search_bbox <- c(5.28, 51.94, 5.78, 52.33) # BBOX_WGS84 in scripts/config.py

lines <- pdok_features("waterdeel_lijn", search_bbox, names = eem_systeem)
polys <- pdok_features("waterdeel_vlak", search_bbox, names = eem_systeem)
waters <- rbind(lines[, "lokaal_id"], polys[, "lokaal_id"])
eem <- polys[dplyr::coalesce(polys$naamnl, polys$naamofficieel) == "Eem", ]
message("Waterways: ", nrow(lines), " lines, ", nrow(polys), " polygons")

# Frame: all waterways plus 2 km, rounded to 1 km
bb <- sf::st_bbox(sf::st_buffer(waters, 2000))
bbox_rd <- unname(c(floor(bb[1:2] / 1000) * 1000, ceiling(bb[3:4] / 1000) * 1000))
message("Frame (RD): ", paste(bbox_rd, collapse = ", "))

rem_file <- file.path(out_dir, "eemsysteem_rem_5m.tif")
dtm_file <- file.path(raw_dir, "ahn_dtm_5m_filled.tif")

pts_file <- file.path(out_dir, "eemsysteem_waterpeilpunten.gpkg")

if (file.exists(dtm_file) && file.exists(pts_file)) {
  # Re-use the terrain and the water level points; delete them to recompute
  dtm_filled <- terra::rast(dtm_file)
  level_pts <- thin_points(sf::st_read(pts_file, quiet = TRUE), 100)
} else {
  dtm <- ahn_dtm(bbox_rd, res = res, tile_m = 10000, dir = raw_dir)
  dtm <- terra::crop(dtm, terra::ext(bbox_rd[1], bbox_rd[3], bbox_rd[2], bbox_rd[4]))
  level_pts <- river_level_points(dtm, waters, spacing = 100, bank_width = 15, fast = TRUE)
  dtm_filled <- fill_gaps(dtm, passes = 3)
  rm(dtm)
  terra::writeRaster(dtm_filled, dtm_file, overwrite = TRUE, gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  sf::st_write(level_pts, pts_file, delete_dsn = TRUE, quiet = TRUE)
}
message("Water level points: ", nrow(level_pts),
        " (z ", paste(round(range(level_pts$z), 2), collapse = " to "), " m NAP)")
level <- idw_surface(level_pts, dtm_filled, k = 128, power = 1.5, coarse_res = 100)
rem <- relative_elevation(dtm_filled, level)
rm(level)
terra::writeRaster(rem, rem_file, overwrite = TRUE, gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))

sources <- "Bronnen: AHN4 dtm 0,5 m via PDOK, herbemonsterd naar 5 m (CC0); TOP10NL waterdelen, Kadaster (CC BY 4.0)."
title <- "De Eem en haar beken"

png_file <- file.path(out_dir, "eemsysteem_rem_boven-onder.png")
if (!file.exists(png_file)) {
  render_rem(
    rem, dtm_filled, polys, file = png_file,
    range = c(-4, 6), gamma = 0.5, style = "boven-onder", width = 3000, title = title,
    caption = paste0("Relatief hoogtemodel: maaiveld ten opzichte van het waterpeil van de Eem en de beken ",
                     "(benaderd via de laagste oever).\n", sources)
  )
}

png_file <- file.path(out_dir, "eemsysteem_patroon.png")
if (!file.exists(png_file)) {
  render_rem(
    local_relief(dtm_filled, radius = 250, coarse = 4), dtm_filled, polys, file = png_file,
    range = c(-0.8, 0.8), gamma = 1, style = "patroon", width = 3000, title = title,
    caption = paste0("Lokaal reli\u00ebf: maaiveld ten opzichte van het gemiddelde in een straal van 250 m.\n", sources),
    legend_label = "meter ten opzichte van de omgeving (250 m)"
  )
}

render_river_rem(
  rem, dtm_filled, waters, waters,
  file = file.path(out_dir, "eemsysteem_rem_rivier.png"),
  max_height = 3, max_depth = 3, max_dist = 700, width = 3000, title = title,
  caption = paste0("Relatief hoogtemodel van de beekdalen: alleen wat laag en dicht bij het water ligt, ",
                   "de rest vervaagt.\n", sources)
)

# Optional layer for the web map: brooks and Eem transparent where drawn as
# polygons, soft edge 1-2 km from the water.
web_png <- file.path(out_dir, "eemsysteem_rem_web.png")
rem_web_overlay(rem, dtm_filled, waters, web_png, "web/rem.json", res = 25,
                fade = c(1000, 2000), range = c(-4, 6), gamma = 0.5)
status <- system2("python3", c("-c", shQuote(paste0(
  "from PIL import Image; Image.open('", web_png, "').save('web/rem.webp', quality=80, method=6)"
))))
if (status != 0) warning("Could not write web/rem.webp (needs Python with Pillow); ", web_png, " is there.")
message("Done: ", out_dir)
