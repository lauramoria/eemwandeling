# Step 19: toxic pressure of substance mixtures (msPAF) per measuring point,
# as an optional layer of the web map (off by default).
#
# Uses the measurements of Waterschap Vallei en Veluwe and Rijkswaterstaat
# from the Waterkwaliteitsportaal (downloaded in step 16, reused from
# data/raw/wkp/) and the species sensitivity distributions of Posthuma et al.
# (2019). Per sample the mixture toxic pressure msPAF is calculated for the
# chronic (NOEC) and acute (EC50) endpoint, following the chemistry track of
# the key factor Toxicity (SFTox version 2, STOWA), and summarised per point
# and year in the five classes of chemical pollution.
#
# The SSD file is not in this repository (licence CC BY-NC 4.0). Download
# etc4373-sup-0002-supmat.xlsx from doi:10.1002/etc.4373 and put it in
# data/raw/ssd/. See docs/toxische_druk.md.
#
# Outputs:
#   web/wkp_mspaf.json                        layer data (embedded by step 08)
#   output/waterkwaliteit/mspaf_per_monster.csv   per sample: msPAF and class
#   output/waterkwaliteit/mspaf_stoffen.csv       per substance: contribution
#   output/waterkwaliteit/ssd_gebruikt.csv        per substance: SSD used
#
# Run from the repository root: Rscript scripts/19_toxische_druk_mspaf.R
# (or Rscript scripts/run_pipeline.R 19). Needs R packages: httr2, dplyr, sf,
# jsonlite, readxl.
# Sources: Informatiehuis Water, Waterkwaliteitsportaal (data owners:
# Waterschap Vallei en Veluwe and Rijkswaterstaat); Posthuma et al. (2019),
# doi:10.1002/etc.4373; STOWA, sleutelfactor Toxiciteit (SFTox 2).

source("R/wkp.R")
source("R/wkp_series.R")
source("R/mspaf.R")

years <- 2019:2025
raw_dir <- "data/raw/wkp"
raw_dir_rws <- "data/raw/wkp/rws"
ssd_dir <- "data/raw/ssd"
out_dir <- "output/waterkwaliteit"
max_dist <- 2000
max_dist_rws <- 3000
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
today <- format(Sys.Date(), "%d-%m-%Y")

ssd_file <- head(list.files(ssd_dir, pattern = "\\.xlsx$", full.names = TRUE), 1)
if (length(ssd_file) == 0) {
  stop("Geen SSD-bestand in ", ssd_dir, ": zie docs/toxische_druk.md")
}
ssd <- mspaf_ssd(ssd_file)
message("SSD's: ", sum(ssd$ok_noec), " chronisch, ", sum(ssd$ok_ec50), " acuut")

stops <- read.csv("data/stopplaatsen.csv", stringsAsFactors = FALSE, encoding = "UTF-8")

values_for <- function(area, dir, dist) {
  files <- unlist(lapply(years, function(y) {
    message("WKP meetgegevens ", area, " ", y)
    wkp_download(wkp_subjects[["meetgegevens_ow"]], y, area, dir)
  }))
  objecten <- wkp_points_near_stops(files, stops, dist)
  values <- do.call(rbind, lapply(grep("Meetwaarden", files, value = TRUE), mspaf_read,
                                  points = objecten$meetobject))
  objecten$beheerder <- area
  list(points = objecten, values = values)
}

ww <- values_for("Waterschap Vallei en Veluwe", raw_dir, max_dist)
rws <- values_for("Rijkswaterstaat", raw_dir_rws, max_dist_rws)
points <- rbind(ww$points, rws$points)
values <- mspaf_one_form(rbind(ww$values, rws$values))
values$jaar <- as.integer(format(values$datum, "%Y"))

# toxic pressure per sample: all substances, without the substances that also
# occur naturally (metals and major ions), and per substance group
groepen <- read.csv("data/stofgroepen.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
groep_namen <- c("gewasbeschermingsmiddel", "geneesmiddel", "PAK", "metaal of ion")
groep_keys <- c(gewasbeschermingsmiddel = "gbm", geneesmiddel = "med", PAK = "pak",
                `metaal of ion` = "met")

per_sample <- function(exclude, suffix, include = NULL) {
  v <- values
  if (!is.null(include)) v <- v[v$cas %in% include, , drop = FALSE]
  noec <- mspaf_mixture(v, ssd, "noec", exclude = exclude)
  ec50 <- mspaf_mixture(v, ssd, "ec50", exclude = exclude)
  out <- dplyr::full_join(
    noec[, c("meetobject", "datum", "mspaf", "n_stoffen", "stof_top")],
    ec50[, c("meetobject", "datum", "mspaf")],
    by = c("meetobject", "datum"), suffix = c("_noec", "_ec50"))
  out$klasse <- mspaf_class(out$mspaf_noec, out$mspaf_ec50)
  names(out) <- paste0(names(out), suffix)
  names(out)[1:2] <- c("meetobject", "datum")
  out
}

samples <- dplyr::full_join(per_sample(NULL, ""), per_sample(mspaf_natural, "_z"),
                            by = c("meetobject", "datum"))
for (g in groep_namen) {
  cas_g <- groepen$cas[groepen$groep == g]
  samples <- dplyr::full_join(samples, per_sample(NULL, paste0("_", groep_keys[[g]]),
                                                  include = cas_g),
                              by = c("meetobject", "datum"))
}
samples$jaar <- as.integer(format(samples$datum, "%Y"))

# how many substances were measured per sample, and how many were below the
# detection limit: a low toxic pressure only means something when enough
# substances were actually measured
gemeten <- values |>
  dplyr::group_by(.data$meetobject, .data$datum) |>
  dplyr::summarise(n_gemeten = dplyr::n_distinct(.data$cas),
                   n_onder = dplyr::n_distinct(.data$cas[.data$limiet == "<"]),
                   .groups = "drop")
samples <- dplyr::left_join(samples, gemeten, by = c("meetobject", "datum"))
write.csv(samples, file.path(out_dir, "mspaf_per_monster.csv"), row.names = FALSE)

max_na <- function(x) if (all(is.na(x))) NA_real_ else max(x, na.rm = TRUE)

# contribution per substance, over all samples (largest single PAF)
ssd_use <- ssd[ssd$ok_ec50 | ssd$ok_noec, , drop = FALSE]
bijdrage <- values[values$limiet == "" & values$waarde > 0, , drop = FALSE] |>
  dplyr::inner_join(ssd_use[, c("cas", "stof", "mu_ec50", "sigma_ec50", "mu_noec", "sigma_noec")],
                    by = "cas")
bijdrage$paf_ec50 <- mspaf_paf(bijdrage$waarde, bijdrage$mu_ec50, bijdrage$sigma_ec50)
bijdrage$paf_noec <- mspaf_paf(bijdrage$waarde, bijdrage$mu_noec, bijdrage$sigma_noec)
stoffen <- bijdrage |>
  dplyr::group_by(.data$meetobject, .data$cas, .data$stofnaam) |>
  dplyr::summarise(n = dplyr::n(),
                   paf_noec_max = max_na(.data$paf_noec),
                   paf_ec50_max = max_na(.data$paf_ec50),
                   natuurlijk = .data$cas[1] %in% mspaf_natural,
                   .groups = "drop")
write.csv(stoffen, file.path(out_dir, "mspaf_stoffen.csv"), row.names = FALSE)

# overview of the SSDs used: one row per measured substance, with the SSD
# parameters, the quality score and whether the substance counts
ssd_tabel <- mspaf_ssd_table(values, ssd, groepen)
ssd_tabel$paf_noec_max <- NA_real_
ssd_tabel$paf_ec50_max <- NA_real_
top <- bijdrage |>
  dplyr::group_by(.data$cas) |>
  dplyr::summarise(noec = max_na(.data$paf_noec), ec50 = max_na(.data$paf_ec50),
                   .groups = "drop")
i <- match(ssd_tabel$cas, top$cas)
ssd_tabel$paf_noec_max <- top$noec[i]
ssd_tabel$paf_ec50_max <- top$ec50[i]
write.csv(ssd_tabel, file.path(out_dir, "ssd_gebruikt.csv"), row.names = FALSE)
message("SSD-tabel: ", nrow(ssd_tabel), " gemeten stoffen, ",
        sum(ssd_tabel$meegeteld), " met een bruikbare SSD")

# per point and year: the worst sample of that year (measures are prioritised
# from the highest toxic pressure, SFTox rule of thumb 1)
per_jaar <- samples |>
  dplyr::group_by(.data$meetobject, .data$jaar) |>
  dplyr::summarise(
    n = dplyr::n(),
    noec = max_na(.data$mspaf_noec),
    ec50 = max_na(.data$mspaf_ec50),
    noec_z = max_na(.data$mspaf_noec_z),
    ec50_z = max_na(.data$mspaf_ec50_z),
    gemeten = max_na(.data$n_gemeten),
    dplyr::across(dplyr::all_of(paste0("mspaf_noec_", groep_keys)), max_na,
                  .names = "noec_{.col}"),
    dplyr::across(dplyr::all_of(paste0("mspaf_ec50_", groep_keys)), max_na,
                  .names = "ec50_{.col}"),
    .groups = "drop")
names(per_jaar) <- sub("mspaf_(noec|ec50)_", "", names(per_jaar))
per_jaar$klasse <- mspaf_class(per_jaar$noec, per_jaar$ec50)
per_jaar$klasse_z <- mspaf_class(per_jaar$noec_z, per_jaar$ec50_z)

keep <- unique(per_jaar$meetobject)
points <- points[points$meetobject %in% keep, , drop = FALSE]
ll <- sf::st_coordinates(sf::st_transform(sf::st_as_sf(points, coords = c("x", "y"), crs = 28992), 4326))
points$lon <- ll[, 1]
points$lat <- ll[, 2]

punten <- lapply(seq_len(nrow(points)), function(i) {
  pt <- points[i, ]
  j <- per_jaar[per_jaar$meetobject == pt$meetobject, , drop = FALSE]
  j <- j[order(j$jaar), , drop = FALSE]
  s <- stoffen[stoffen$meetobject == pt$meetobject, , drop = FALSE]
  s <- s[order(-s$paf_ec50_max), , drop = FALSE]
  s <- utils::head(s[is.finite(s$paf_ec50_max) & s$paf_ec50_max > 0.001, , drop = FALSE], 5)
  list(
    id = pt$meetobject, naam = pt$omschrijving, beheerder = pt$beheerder,
    lat = round(pt$lat, 5), lon = round(pt$lon, 5),
    jaren = I(j$jaar), n = I(j$n), gemeten = I(j$gemeten),
    noec = I(signif(j$noec, 3)), ec50 = I(signif(j$ec50, 3)),
    noec_z = I(signif(j$noec_z, 3)), ec50_z = I(signif(j$ec50_z, 3)),
    klasse = I(j$klasse), klasse_z = I(j$klasse_z),
    groepen = stats::setNames(lapply(groep_keys, function(k) {
      list(noec = I(signif(j[[paste0("noec_", k)]], 3)),
           ec50 = I(signif(j[[paste0("ec50_", k)]], 3)))
    }), groep_keys),
    stoffen = lapply(seq_len(nrow(s)), function(k) {
      list(naam = s$stofnaam[k], paf = signif(s$paf_ec50_max[k], 2),
           natuurlijk = isTRUE(s$natuurlijk[k]))
    })
  )
})

periode <- paste0(min(years), "\u2013", max(years))
layer <- list(
  periode = periode,
  opgehaald = today,
  bron = paste0("Toxische druk berekend uit metingen van het Waterkwaliteitsportaal ",
                "(Informatiehuis Water), ", periode, ", data Waterschap Vallei en Veluwe en ",
                "Rijkswaterstaat, opgehaald ", today,
                ". Methode: chemiespoor van de sleutelfactor Toxiciteit (STOWA, SFTox 2). ",
                "Soortgevoeligheidsverdelingen: Posthuma et al. (2019), doi:10.1002/etc.4373 ",
                "(CC BY-NC 4.0)."),
  groepen = lapply(groep_namen, function(g) {
    list(key = unname(groep_keys[[g]]), label = g,
         stoffen = length(groepen$cas[groepen$groep == g]))
  }),
  klassen = lapply(seq_len(nrow(mspaf_classes)), function(i) {
    list(klasse = mspaf_classes$klasse[i], label = mspaf_classes$label[i],
         kleur = mspaf_classes$kleur[i])
  }),
  punten = punten
)
jsonlite::write_json(layer, "web/wkp_mspaf.json", auto_unbox = TRUE, digits = NA, na = "null")

message("Klaar: ", nrow(points), " meetpunten, ", nrow(samples), " monsters, ",
        nrow(stoffen), " stof-punt-combinaties -> web/wkp_mspaf.json")
