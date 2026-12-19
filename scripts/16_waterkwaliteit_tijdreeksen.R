# Step 16: water quality time series per measuring point, as an optional
# layer of the web map (off by default).
#
# Downloads the surface water measurements of Waterschap Vallei en Veluwe and
# Rijkswaterstaat (Eemmeer) from the WKP download module (one file per
# measuring year, reused when present in data/raw/wkp/), keeps the points near
# the stops and per point the series of transparency, water depth, total P,
# total N, N/P ratio, iron, sulphate, chloride, calcium, conductivity (EGV),
# ammonium, chlorophyll-a and duckweed cover. Parameters a point lacks are
# listed in the layer, not left out silently.
#
# Outputs:
#   web/wkp_reeksen.json                          layer data (embedded by step 08)
#   output/waterkwaliteit/wkp_reeksen_beschikbaar.csv  per point and parameter: n
#
# Run from the repository root: Rscript scripts/16_waterkwaliteit_tijdreeksen.R
# (or Rscript scripts/run_pipeline.R 16). Needs R packages: httr2, dplyr, sf,
# jsonlite. First run: ~25 MB per year for the water board, ~10 MB zipped
# (120 MB unzipped) per year for Rijkswaterstaat.
# Source: Informatiehuis Water, Waterkwaliteitsportaal (data owners:
# Waterschap Vallei en Veluwe and Rijkswaterstaat).

source("R/wkp.R")
source("R/wkp_series.R")

years <- 2019:2025
raw_dir <- "data/raw/wkp"
raw_dir_rws <- "data/raw/wkp/rws"
out_dir <- "output/waterkwaliteit"
max_dist <- 2000 # water board points within 2 km of a stop (as in step 12)
max_dist_rws <- 3000 # Rijkswaterstaat points (Eemmeer) within 3 km of a stop
min_samples <- 4 # a point needs this many sample dates for a line
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
today <- format(Sys.Date(), "%d-%m-%Y")

stops <- read.csv("data/stopplaatsen.csv", stringsAsFactors = FALSE, encoding = "UTF-8")

#' Points of one water manager near the stops, with their series
#'
#' @param area Water manager name in the WKP.
#' @param dir Download folder.
#' @param dist Search radius in metres.
#' @return List with `points` (meetobject, omschrijving, x, y) and `values`.
series_for <- function(area, dir, dist) {
  files <- unlist(lapply(years, function(y) {
    message("WKP meetgegevens ", area, " ", y)
    wkp_download(wkp_subjects[["meetgegevens_ow"]], y, area, dir)
  }))
  objecten <- wkp_points_near_stops(files, stops, dist)
  values <- do.call(rbind, lapply(grep("Meetwaarden", files, value = TRUE), wkp_series_read,
                                  points = objecten$meetobject))
  list(points = objecten, values = values)
}

ww <- series_for("Waterschap Vallei en Veluwe", raw_dir, max_dist)
rws <- series_for("Rijkswaterstaat", raw_dir_rws, max_dist_rws)
ww$points$beheerder <- "Waterschap Vallei en Veluwe"
rws$points$beheerder <- "Rijkswaterstaat"

points <- rbind(ww$points, rws$points)
values <- rbind(ww$values, rws$values) |> wkp_series_one_form() |> wkp_series_cut_top()
grens <- attr(values, "grens")
for (k in names(grens)) message("Bovenste percentiel ", k, " weggelaten boven ", signif(grens[[k]], 3))
values <- rbind(values, wkp_np_ratio(values))

# keep points with enough sample dates for at least one line
dates <- values |>
  dplyr::group_by(.data$meetobject) |>
  dplyr::summarise(n_datums = dplyr::n_distinct(.data$datum), .groups = "drop")
keep <- dates$meetobject[dates$n_datums >= min_samples]
points <- points[points$meetobject %in% keep, , drop = FALSE]
values <- values[values$meetobject %in% keep, , drop = FALSE]

inventory <- wkp_series_inventory(values, points$meetobject) |>
  dplyr::left_join(points[, c("meetobject", "omschrijving", "beheerder")], by = "meetobject")
write.csv(inventory, file.path(out_dir, "wkp_reeksen_beschikbaar.csv"), row.names = FALSE)

ll <- sf::st_coordinates(sf::st_transform(sf::st_as_sf(points, coords = c("x", "y"), crs = 28992), 4326))
points$lon <- ll[, 1]
points$lat <- ll[, 2]
points$bron <- paste0("Waterkwaliteitsportaal (Informatiehuis Water), data ", points$beheerder)

periode <- paste0(min(years), "\u2013", max(years))
layer <- wkp_series_json(points, values, list(
  periode = periode,
  opgehaald = today,
  bron = paste0("Waterkwaliteitsportaal (Informatiehuis Water), meetgegevens oppervlaktewater ",
                periode, ", data Waterschap Vallei en Veluwe en Rijkswaterstaat (Eemmeer), opgehaald ",
                today, ". Meetjaar 2026 staat er nog niet in.")
))
jsonlite::write_json(layer, "web/wkp_reeksen.json", auto_unbox = TRUE, digits = NA)

message("Klaar: ", nrow(points), " meetpunten (", sum(points$beheerder == "Rijkswaterstaat"),
        " Rijkswaterstaat), ", nrow(values), " waarden, ", periode, " -> web/wkp_reeksen.json")
