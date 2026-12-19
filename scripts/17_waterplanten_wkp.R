# Step 17: water plants per measuring point, for the optional water quality
# layer of the web map (step 16).
#
# For each measuring point of web/wkp_reeksen.json with vegetation records of
# the water board (2019-2025), counts per year the species per quality class
# of the KRW species list of the water type of the point (desired, less
# desired, undesired, not on the list), for emergent, submerged and floating
# plants apart, plus the total cover of each growth form.
#
# Sources (WKP download module, no login):
#   subject 15  measurements of Waterschap Vallei en Veluwe (as step 16)
#   subject 52  KRW maatlat overige waterflora, version 2026 (species lists,
#               score per abundance class, conversion of cover to classes)
#   subject 50  EBEO dataset, version 2025 (growth form per species)
#
# Output: web/wkp_waterplanten.json (embedded by step 08) and
#   output/waterkwaliteit/wkp_waterplanten_soorten.csv (one row per species
#   record with category, score and class, to check).
#
# Run after step 16 from the repository root:
#   Rscript scripts/17_waterplanten_wkp.R  (or Rscript scripts/run_pipeline.R 17)
# Needs R packages: httr2, dplyr, jsonlite.

source("R/wkp.R")
source("R/wkp_flora.R")

years <- 2019:2025
raw_dir <- "data/raw/wkp"
out_dir <- "output/waterkwaliteit"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
today <- format(Sys.Date(), "%d-%m-%Y")

layer <- jsonlite::fromJSON("web/wkp_reeksen.json", simplifyVector = FALSE)
points <- vapply(layer$punten, `[[`, "", "id")

# 1. Reference lists ---------------------------------------------------------
maatlat_files <- wkp_download(52L, 2026L, "Nederland", raw_dir, area_level = "nederland")
ebeo_files <- wkp_download(50L, 2025L, "Nederland", raw_dir, area_level = "nederland")
read_one <- function(files, pattern) wkp_read_csv(grep(pattern, files, value = TRUE, fixed = TRUE)[1])
lists <- list(
  R = read_one(maatlat_files, "lijst van scorende soorten - R-typen"),
  helofyten = read_one(maatlat_files, "lijst van scorende soorten - M-typen (Helofyten)"),
  hydrofyten = read_one(maatlat_files, "lijst van scorende soorten - M-typen (Hydrofyten)")
)
scores <- read_one(maatlat_files, "score per abundantieklasse")
groups <- read_one(maatlat_files, "maatlatconstanten_")
conversion <- read_one(maatlat_files, "conversietabel soorten macrofyten")
growth <- flora_growth_form(read_one(ebeo_files, "EBEO-dataset"))

# 2. Vegetation records of the points ----------------------------------------
files <- unlist(lapply(years, function(y) {
  wkp_download(wkp_subjects[["meetgegevens_ow"]], y, "Waterschap Vallei en Veluwe", raw_dir)
}))
records <- do.call(rbind, lapply(grep("Meetwaarden", files, value = TRUE), function(p) {
  x <- wkp_read_csv(p)
  x[x$MeetobjectCode %in% points & x$GrootheidCode == "BEDKG", , drop = FALSE]
}))
types <- do.call(rbind, lapply(grep("Meetobjecten", files, value = TRUE), wkp_read_csv)) |>
  dplyr::filter(.data$MeetobjectCode %in% points, !is.na(.data$KRWwatertypeCode)) |>
  dplyr::arrange(dplyr::desc(.data$Meetjaar)) |>
  dplyr::distinct(.data$MeetobjectCode, .keep_all = TRUE) |>
  dplyr::select(meetobject = "MeetobjectCode", type = "KRWwatertypeCode")

taxa <- records[!is.na(records$BiotaxonNaam), , drop = FALSE]
taxa <- data.frame(
  meetobject = taxa$MeetobjectCode,
  jaar = as.integer(substr(ifelse(is.na(taxa$Monsterophaaldatum), taxa$Begindatum,
                                  taxa$Monsterophaaldatum), 1, 4)),
  taxon = flora_species(taxa$BiotaxonNaam),
  naam_nl = taxa$BiotaxonNaam_Nederlands,
  abundantie = flora_abundance(as.numeric(taxa$Numeriekewaarde), taxa$HoedanigheidCode, conversion),
  stringsAsFactors = FALSE
)
taxa <- taxa[!is.na(taxa$abundantie) & taxa$jaar %in% years, , drop = FALSE]
# one record per point, year and species: the highest abundance class over the zones
taxa <- taxa |>
  dplyr::group_by(.data$meetobject, .data$jaar, .data$taxon) |>
  dplyr::summarise(naam_nl = dplyr::first(stats::na.omit(.data$naam_nl), default = NA_character_),
                   abundantie = max(.data$abundantie), .groups = "drop") |>
  dplyr::left_join(types, by = "meetobject") |>
  dplyr::left_join(growth, by = "taxon")
# taxa only known at genus level (e.g. Callitriche): the growth form of the
# genus itself, else the most common growth form of its species in EBEO
taxa$groeivorm[is.na(taxa$groeivorm)] <- flora_genus_form(taxa$taxon[is.na(taxa$groeivorm)], growth)
taxa <- taxa[!is.na(taxa$type), , drop = FALSE]

taxa$categorie <- NA_integer_
taxa$score <- NA_real_
taxa$maatlatgroep <- NA_character_
for (tp in unique(taxa$type)) {
  i <- which(taxa$type == tp)
  taxa$categorie[i] <- flora_category(taxa$taxon[i], taxa$groeivorm[i], tp, lists)
  g <- groups$Maatlatgroep[groups$KRWwatertype.code == tp]
  grp <- if (grepl("^R", tp)) g[1] else ifelse(taxa$groeivorm[i] %in% "emers",
                                               grep("helofyten", g, value = TRUE)[1],
                                               grep("hydrofyten", g, value = TRUE)[1])
  grp <- rep_len(grp, length(i))
  taxa$score[i] <- vapply(seq_along(i), function(k) {
    flora_score(taxa$categorie[i[k]], taxa$abundantie[i[k]], grp[k], scores)
  }, numeric(1))
  taxa$maatlatgroep[i] <- grp
}
taxa$klasse <- flora_class(taxa$score)
taxa$groeivorm[is.na(taxa$groeivorm)] <- "onbekend"
write.csv(taxa, file.path(out_dir, "wkp_waterplanten_soorten.csv"), row.names = FALSE)

# 3. Total cover per growth form ---------------------------------------------
cover <- records[is.na(records$BiotaxonNaam) & records$EenheidCode == "%", , drop = FALSE]
cover <- data.frame(
  meetobject = cover$MeetobjectCode,
  jaar = as.integer(substr(ifelse(is.na(cover$Monsterophaaldatum), cover$Begindatum,
                                  cover$Monsterophaaldatum), 1, 4)),
  parameter = cover$ParameterCode, waarde = as.numeric(cover$Numeriekewaarde),
  stringsAsFactors = FALSE
)
cover$groeivorm <- c(EMSPTN = "emers", sSUBMSPTDAGN = "ondergedoken", GROTDBPTN = "drijvend",
                     KROOS = "drijvend", FLAB = "drijvend")[cover$parameter]
cover <- cover[!is.na(cover$groeivorm) & !is.na(cover$waarde), , drop = FALSE] |>
  # highest value over the zones per parameter, then floating forms added up
  dplyr::group_by(.data$meetobject, .data$jaar, .data$groeivorm, .data$parameter) |>
  dplyr::summarise(waarde = max(.data$waarde), .groups = "drop") |>
  dplyr::group_by(.data$meetobject, .data$jaar, .data$groeivorm) |>
  dplyr::summarise(bedekking = min(100, sum(.data$waarde)), .groups = "drop")

# 4. JSON for the web map ----------------------------------------------------
klassen <- c("gewenst", "minder gewenst", "ongewenst", "niet op de soortenlijst")
vormen <- c("emers", "ondergedoken", "drijvend")
label <- function(t, nl) ifelse(is.na(nl) | nl == "", t, paste0(nl, " (", t, ")"))
punten <- lapply(split(taxa, taxa$meetobject), function(d) {
  jaren <- sort(unique(d$jaar))
  list(
    type = d$type[1],
    maatlat = unique(stats::na.omit(d$maatlatgroep)),
    jaren = lapply(jaren, function(y) {
      dy <- d[d$jaar == y, , drop = FALSE]
      list(jaar = y, vormen = stats::setNames(lapply(vormen, function(v) {
        dv <- dy[dy$groeivorm == v, , drop = FALSE]
        b <- cover$bedekking[cover$meetobject == d$meetobject[1] & cover$jaar == y & cover$groeivorm == v]
        out <- lapply(klassen, function(k) I(sort(label(dv$taxon, dv$naam_nl)[dv$klasse == k])))
        names(out) <- klassen
        list(soorten = out, bedekking = if (length(b)) b[1] else NULL)
      }), vormen))
    })
  )
})
jsonlite::write_json(list(
  bron = paste0("Waterkwaliteitsportaal (Informatiehuis Water): vegetatieopnamen Waterschap Vallei en Veluwe ",
                min(years), "\u2013", max(years), "; KRW-maatlat overige waterflora, soortensamenstelling, versie 2026; ",
                "groeivorm uit de EBEO-dataset, versie 2025. Opgehaald ", today, "."),
  klassen = klassen,
  punten = punten
), "web/wkp_waterplanten.json", auto_unbox = TRUE, digits = NA)

message("Klaar: ", length(punten), " meetpunten met waterplanten, ", nrow(taxa), " soortwaarnemingen; ",
        round(100 * mean(taxa$klasse == "niet op de soortenlijst")), "% niet op de soortenlijst -> web/wkp_waterplanten.json")
