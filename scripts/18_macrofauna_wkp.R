# Step 18: macrofauna per measuring point, grouped with the EBEO dataset, for
# the optional water quality layer of the web map (step 16).
#
# For each measuring point of web/wkp_reeksen.json with macrofauna samples of
# the water board (2019-2025), shows per sample year the share of the taxa
# per category of flow (stroming), organic load (saprobie), nutrient level
# (trofie), acidity (zuurgraad) and substrate (substraat).
#
# Sources (WKP download module, no login):
#   subject 15  measurements of Waterschap Vallei en Veluwe (as step 16)
#   subject 50  EBEO dataset, version 2025 (preferences per taxon)
#
# A sample counts as a macrofauna sample when at least one of its taxa is a
# macrofauna taxon in the EBEO dataset; taxa of that sample that EBEO lists
# as fish, diatoms, desmids or plants are left out.
#
# Output: web/wkp_macrofauna.json (embedded by step 08) and
#   output/waterkwaliteit/wkp_macrofauna_profiel.csv.
#
# Run after step 16 from the repository root:
#   Rscript scripts/18_macrofauna_wkp.R  (or Rscript scripts/run_pipeline.R 18)
# Needs R packages: httr2, dplyr, jsonlite.

source("R/wkp.R")
source("R/wkp_macrofauna.R")

years <- 2019:2025
raw_dir <- "data/raw/wkp"
out_dir <- "output/waterkwaliteit"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
today <- format(Sys.Date(), "%d-%m-%Y")

layer <- jsonlite::fromJSON("web/wkp_reeksen.json", simplifyVector = FALSE)
points <- vapply(layer$punten, `[[`, "", "id")

ebeo <- wkp_read_csv(wkp_download(50L, 2025L, "Nederland", raw_dir, area_level = "nederland")[1])
shares <- mf_taxon_shares(ebeo)
macrofauna <- unique(ebeo$Taxonnaam[ebeo$Taxontype == "Macrofauna"])
other <- setdiff(unique(ebeo$Taxonnaam[ebeo$Taxontype != "Macrofauna"]), macrofauna)

files <- unlist(lapply(years, function(y) {
  wkp_download(wkp_subjects[["meetgegevens_ow"]], y, "Waterschap Vallei en Veluwe", raw_dir)
}))
counts <- do.call(rbind, lapply(grep("Meetwaarden", files, value = TRUE), function(p) {
  x <- wkp_read_csv(p)
  x[x$MeetobjectCode %in% points & x$GrootheidCode == "AANTL" & !is.na(x$BiotaxonNaam), , drop = FALSE]
}))
mf_samples <- unique(counts$MonsterIdentificatie[counts$BiotaxonNaam %in% macrofauna])
taxa <- counts[counts$MonsterIdentificatie %in% mf_samples & !counts$BiotaxonNaam %in% other, , drop = FALSE]
taxa <- data.frame(
  meetobject = taxa$MeetobjectCode,
  jaar = as.integer(substr(ifelse(is.na(taxa$Monsterophaaldatum), taxa$Begindatum,
                                  taxa$Monsterophaaldatum), 1, 4)),
  taxon = taxa$BiotaxonNaam,
  stringsAsFactors = FALSE
)
taxa <- taxa[taxa$jaar %in% years, , drop = FALSE]

profile <- mf_profile(taxa, shares)
write.csv(profile, file.path(out_dir, "wkp_macrofauna_profiel.csv"), row.names = FALSE)

punten <- lapply(split(profile, profile$meetobject), function(d) {
  lapply(sort(unique(d$jaar)), function(y) {
    dy <- d[d$jaar == y, , drop = FALSE]
    list(
      jaar = y, n_taxa = dy$n_taxa[1],
      kenmerken = stats::setNames(lapply(names(mf_traits), function(k) {
        dk <- dy[dy$kenmerk == k, , drop = FALSE]
        list(n = if (nrow(dk)) dk$n_met_indicatie[1] else 0L,
             a = I(round(vapply(mf_traits[[k]], function(c) sum(dk$aandeel[dk$categorie == c]), numeric(1)), 3)))
      }), names(mf_traits))
    )
  })
})
jsonlite::write_json(list(
  bron = paste0("Waterkwaliteitsportaal (Informatiehuis Water): macrofauna Waterschap Vallei en Veluwe ",
                min(years), "\u2013", max(years), "; voorkeuren per taxon uit de EBEO-dataset, versie 2025. Opgehaald ",
                today, "."),
  kenmerken = lapply(names(mf_traits), function(k) list(naam = k, categorieen = I(mf_traits[[k]]))),
  punten = punten
), "web/wkp_macrofauna.json", auto_unbox = TRUE, digits = NA)

message("Klaar: ", length(punten), " meetpunten met macrofauna, ", nrow(dplyr::distinct(taxa)),
        " taxonwaarnemingen -> web/wkp_macrofauna.json")
