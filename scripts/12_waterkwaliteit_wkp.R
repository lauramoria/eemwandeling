# Step 12: water quality measurements near the stops, from the Waterkwaliteitsportaal.
#
# Downloads the surface water measurements of Waterschap Vallei en Veluwe from
# the WKP download module (one file per measuring year), the KRW goals and the
# official KRW assessment results. Keeps total N, total P, nitrate, phosphate,
# E. coli and imidacloprid, links the measuring points to the stops in
# data/stopplaatsen.csv and summarises per point and year against the KRW goal
# of the water body.
#
# Outputs (output/waterkwaliteit/):
#   wkp_meetpunten_stops.csv  measuring points within 2 km of each stop
#   wkp_metingen.csv          the individual measurements of those points
#   wkp_samenvatting.csv      per point, year and parameter: n, means, max, norm, class
#   wkp_krw_toetsing.csv      official KRW assessment (WKP) of the KRW points nearby
#
# Run from the repository root: Rscript scripts/12_waterkwaliteit_wkp.R
# (or Rscript scripts/run_pipeline.R 12).
# Needs R packages: httr2, dplyr. Downloads ~25 MB per year (about 30 s each).
# Source: Informatiehuis Water, Waterkwaliteitsportaal (data owner: Waterschap
# Vallei en Veluwe). The WKP publishes a measuring year about a year later.

source("R/wkp.R")

years <- 2019:2025
area <- "Waterschap Vallei en Veluwe"
reporting_year <- 2025 # KRW goals and assessment as reported in 2025
raw_dir <- "data/raw/wkp"
out_dir <- "output/waterkwaliteit"
max_dist <- 2000
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

stops <- read.csv("data/stopplaatsen.csv", stringsAsFactors = FALSE)

# 1. Download ---------------------------------------------------------------
files <- lapply(years, function(y) {
  message("WKP meetgegevens ", y)
  wkp_download(wkp_subjects[["meetgegevens_ow"]], y, area, raw_dir)
})
doelen_file <- wkp_download(wkp_subjects[["krw_doelen"]], reporting_year, area, raw_dir)
toets_files <- wkp_download(wkp_subjects[["krw_toetsresultaten"]], reporting_year, area, raw_dir)

# 2. Measuring points and values --------------------------------------------
read_kind <- function(paths, kind) {
  p <- grep(kind, unlist(paths), value = TRUE)
  do.call(rbind, lapply(p, wkp_read_csv))
}
objecten <- read_kind(files, "Meetobjecten")
waarden <- wkp_select(read_kind(files, "Meetwaarden"))

# one row per point: the newest description, and the water body and KRW point
# from any year (not every year's file fills them in)
first_known <- function(x) dplyr::first(stats::na.omit(x), default = NA_character_)
objecten <- objecten |>
  dplyr::arrange(dplyr::desc(.data$Meetjaar)) |>
  dplyr::group_by(.data$MeetobjectCode) |>
  dplyr::mutate(
    LigtInGeoobjectIdentificatie = first_known(.data$LigtInGeoobjectIdentificatie),
    HoortbijGeoobjectIdentificatie = first_known(.data$HoortbijGeoobjectIdentificatie),
    KRWwatertypeCode = first_known(.data$KRWwatertypeCode)
  ) |>
  dplyr::slice(1) |>
  dplyr::ungroup() |>
  dplyr::transmute(
    meetobject = .data$MeetobjectCode,
    omschrijving = .data$Omschrijving,
    x = as.numeric(.data$GeometriePuntX_RD),
    y = as.numeric(.data$GeometriePuntY_RD),
    krw_watertype = .data$KRWwatertypeCode,
    waterlichaam = .data$LigtInGeoobjectIdentificatie,
    krw_meetpunt = .data$HoortbijGeoobjectIdentificatie
  )

jaren <- waarden |>
  dplyr::mutate(jaar = format(.data$datum, "%Y")) |>
  dplyr::group_by(.data$meetobject) |>
  dplyr::summarise(
    jaren_nutrienten = dplyr::n_distinct(.data$jaar[.data$parameter %in% c("Ntot", "Ptot")]),
    jaren = paste(sort(unique(.data$jaar)), collapse = " "),
    parameters = paste(sort(unique(.data$parameter)), collapse = " "),
    .groups = "drop"
  )
objecten <- dplyr::inner_join(objecten, jaren, by = "meetobject")

# 3. Link to stops ----------------------------------------------------------
koppeling <- wkp_link_stops(stops, objecten, max_dist = max_dist) |>
  dplyr::left_join(objecten, by = "meetobject") |>
  dplyr::left_join(dplyr::select(stops, stop = "id", stop_naam = "naam"), by = "stop")
write.csv(koppeling, file.path(out_dir, "wkp_meetpunten_stops.csv"), row.names = FALSE)

# 4. Measurements and summary -----------------------------------------------
punten <- unique(koppeling$meetobject)
metingen <- waarden[waarden$meetobject %in% punten, , drop = FALSE]
write.csv(metingen, file.path(out_dir, "wkp_metingen.csv"), row.names = FALSE)

doelen <- wkp_read_csv(doelen_file[1])
samenvatting <- wkp_summarise(metingen) |>
  dplyr::left_join(dplyr::select(objecten, "meetobject", "omschrijving", "waterlichaam"),
                   by = "meetobject") |>
  as.data.frame() |>
  wkp_assess(doelen)
write.csv(samenvatting, file.path(out_dir, "wkp_samenvatting.csv"), row.names = FALSE)

# 5. Official KRW assessment of the KRW points nearby -----------------------
toets <- wkp_read_csv(grep("toetsresultaten", toets_files, value = TRUE)[1])
krw_punten <- unique(stats::na.omit(c(koppeling$krw_meetpunt,
                                      grep("KRW$", koppeling$meetobject, value = TRUE))))
toetsing <- toets[toets$MeetobjectCode %in% krw_punten &
                    toets$KRWkwaliteitselementCode %in% c("Ntot", "Ptot", "imdcpd") &
                    as.integer(toets$Meetjaar) >= min(years), ] |>
  dplyr::transmute(
    krw_meetpunt = .data$MeetobjectCode, meetjaar = .data$Meetjaar,
    parameter = .data$KRWkwaliteitselementCode,
    statistiek = .data$WaardebewerkingsmethodeCode,
    waarde = as.numeric(.data$Numeriekewaarde), eenheid = .data$EenheidCode,
    oordeel = .data$ClassificatieOmschrijving, norm = .data$Normwaarde,
    normgroep = .data$NormgroepOmschrijving,
    n_metingen = as.integer(.data$Aantalmeetwaarden_gebruikt)
  ) |>
  dplyr::arrange(.data$krw_meetpunt, .data$parameter, .data$meetjaar, .data$statistiek)
write.csv(toetsing, file.path(out_dir, "wkp_krw_toetsing.csv"), row.names = FALSE)

message("Klaar: ", length(punten), " meetpunten bij ", length(unique(koppeling$stop)),
        " stops; metingen ", min(years), "-", max(years), " -> ", out_dir)
