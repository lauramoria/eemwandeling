# Step 15: AHN elevation map (ground level in m NAP) as an optional layer of
# the web map, in the familiar AHN colours: blue low, red-brown high.
#
# Uses the filled AHN of step 04 when it is there, else the raw AHN of step
# 01, else downloads the AHN DTM at 25 m from the PDOK WCS (about 1 minute).
# Output: web/ahn_kaart.webp + web/ahn_kaart.json (embedded by step 08).
#
# Run from the repository root: Rscript scripts/15_ahn_webkaart.R
# (or Rscript scripts/run_pipeline.R 15). Needs R packages: terra, sf, png,
# magick, jsonlite, tibble, httr2.

source("R/config.R")
source("R/pdok.R")
source("R/rem.R") # hillshade()
source("R/ahn_web.R")

cfg <- eem_config()
candidates <- c(
  file.path(cfg$out, "Eemwandeling_AHN_hoogte_25m_RD.tif"),
  file.path(cfg$raw, sprintf("ahn_dtm_%dm_rd.tif", cfg$ahn_res))
)
src <- candidates[file.exists(candidates)][1]
if (is.na(src)) {
  src <- candidates[2]
  dir.create(dirname(src), recursive = TRUE, showWarnings = FALSE)
  download_ahn(cfg, src)
}
message("AHN: ", src)

dtm <- terra::rast(src)
png_file <- tempfile(fileext = ".png")
ahn_web_overlay(dtm, png_file, "web/ahn_kaart.json")
magick::image_write(magick::image_read(png_file), "web/ahn_kaart.webp", format = "webp", quality = 82)
message(sprintf("web/ahn_kaart.webp: %.1f MB", file.size("web/ahn_kaart.webp") / 1e6))
