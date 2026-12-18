# Step 14: water level areas (peilgebieden) with their target levels, as an
# optional layer of the web map (off by default, like the REM layer).
#
# Source, set with `source_choice` below:
#   "arcgis" - ArcGIS layer "Peilvakken" of Waterschap Vallei en Veluwe:
#              areas plus minimum/maximum target level, lower/upper limit and
#              basis (peilenplan or peilbesluit). No summer/winter level.
#   "pdok"   - PDOK Waterschappen Waterbeheergebieden IMWA, peilbesluitgebied:
#              the same areas, without levels (CC BY-SA 4.0).
# See R/peil.R and docs/peil.md for licences and assumptions.
#
# Output: web/peil.json (embedded by step 08) and output/peil/peilgebieden.gpkg.
#
# Run from the repository root: Rscript scripts/14_peilgebieden.R [arcgis|pdok]
# (or Rscript scripts/run_pipeline.R 14). Needs R packages: sf, httr2, jsonlite, dplyr.

source("R/peil.R")

args <- commandArgs(trailingOnly = TRUE)
source_choice <- if (length(args) > 0) args[1] else "arcgis"
search_bbox <- c(5.28, 51.94, 5.78, 52.33) # bbox_wgs84 in R/config.R
out_dir <- "output/peil"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
today <- format(Sys.Date(), "%d-%m-%Y")

if (source_choice == "arcgis") {
  raw <- peil_fetch_arcgis(search_bbox)
  bron <- paste0(
    "Peilvakken, Waterschap Vallei en Veluwe (beheerregister/DAMO, laatst bewerkt april 2025; ",
    "geen licentie vermeld), opgehaald ", today, ". De laag geeft een minimum- en maximumstreefpeil, ",
    "geen zomer- of winterpeil. Streefpeilen, geen gemeten waterstanden; grenzen indicatief."
  )
} else if (source_choice == "pdok") {
  raw <- peil_fetch_pdok(search_bbox)
  bron <- paste0(
    "Peilbesluitgebieden Waterschap Vallei en Veluwe via PDOK, Waterschappen Waterbeheergebieden ",
    "IMWA (Het Waterschapshuis, CC BY-SA 4.0), opgehaald ", today, ". Zonder streefpeilen."
  )
} else {
  stop("Unknown source: ", source_choice, " (use arcgis or pdok)")
}
message("Areas read: ", nrow(raw))

areas <- peil_prepare(raw)
message(sprintf(
  "Areas kept: %d, with level: %d, maximum target level %.2f to %.2f m NAP",
  nrow(areas), sum(!is.na(areas$peil_max)),
  suppressWarnings(min(areas$peil_max, na.rm = TRUE)), suppressWarnings(max(areas$peil_max, na.rm = TRUE))
))

sf::st_write(areas, file.path(out_dir, "peilgebieden.gpkg"), "peilgebieden", delete_dsn = TRUE, quiet = TRUE)
peil_write_web(areas, "web/peil.json", bron)
message(sprintf("-> web/peil.json (%.2f MB)", file.size("web/peil.json") / 1e6))
