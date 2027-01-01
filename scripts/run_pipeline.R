# Run the whole map pipeline, or some steps, in order.
#
#   Rscript scripts/run_pipeline.R            # steps 00-09 (00 = import field checks)
#   Rscript scripts/run_pipeline.R 03 03c 04  # only these steps
#   Rscript scripts/run_pipeline.R 10 11      # relative elevation model (REM),
#                                             # only when asked: ~10 min each
#   Rscript scripts/run_pipeline.R 12         # water quality near the stops from the
#                                             # Waterkwaliteitsportaal, only when asked
#   Rscript scripts/run_pipeline.R 13         # maps to print, only when asked (needs step 11)
#   Rscript scripts/run_pipeline.R 14         # water level areas with target levels (web map
#                                             # layer, off by default), only when asked
#   Rscript scripts/run_pipeline.R 15         # AHN elevation map in AHN colours (web map
#                                             # layer, off by default), only when asked
#   Rscript scripts/run_pipeline.R 16         # water quality time series per measuring point
#                                             # (web map layer, off by default), only when asked
#   Rscript scripts/run_pipeline.R 16 17 18   # ... with water plants (17) and macrofauna (18) per point (both
#                                             # needs web/wkp_reeksen.json of step 16)
#
# Downloads (steps 01, 02b and 03c) are skipped when their files in data/raw/
# exist; delete them to fetch fresh data. A full run with downloads takes
# about 30-45 minutes, without downloads about 15 minutes.
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
cfg <- eem_config(eem_root)

#' Run a stand-alone step script from the repository root
#'
#' @param cfg Configuration from [eem_config()] (unused, for a uniform signature).
#' @param file Script name in scripts/.
#' @return Invisible `NULL`.
run_script <- function(cfg, file) {
  old <- setwd(eem_root)
  on.exit(setwd(old))
  sys.source(file.path("scripts", file), envir = new.env())
  invisible(NULL)
}

steps <- list(
  # field checks shared from QField into ../veld/terug (skipped when that folder is absent)
  "00" = \(cfg) {
    from <- file.path(dirname(cfg$root), "veld", "terug")
    if (dir.exists(from)) import_field_checks(cfg, from)
  },
  "01" = \(cfg) if (!file.exists(file.path(cfg$raw, "top10nl_wegdeel_hartlijn.geojson"))) step_download_pdok(cfg),
  "02" = step_layers,
  "02b" = step_osm_network,
  "03" = step_routes,
  "03c" = step_bgt_check,
  "04" = step_elevation,
  "05" = step_geopackage,
  "06" = step_qgis_project,
  "07" = step_webmap,
  "08" = step_standalone,
  "09" = step_document,
  "10" = \(cfg) run_script(cfg, "10_rem_eem.R"),
  "11" = \(cfg) run_script(cfg, "11_rem_eemsysteem.R"),
  "12" = \(cfg) run_script(cfg, "12_waterkwaliteit_wkp.R"),
  "13" = step_print,
  "14" = \(cfg) run_script(cfg, "14_peilgebieden.R"),
  "15" = \(cfg) run_script(cfg, "15_ahn_webkaart.R"),
  "16" = \(cfg) run_script(cfg, "16_waterkwaliteit_tijdreeksen.R"),
  "17" = \(cfg) run_script(cfg, "17_waterplanten_wkp.R"),
  "18" = \(cfg) run_script(cfg, "18_macrofauna_wkp.R"),
  "19" = \(cfg) run_script(cfg, "19_toxische_druk_mspaf.R"),
  "20" = \(cfg) run_script(cfg, "20_onderweg.R")
)
default_steps <- setdiff(names(steps), c("10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20"))

wanted <- commandArgs(trailingOnly = TRUE)
if (length(wanted) == 0) wanted <- default_steps
unknown <- setdiff(wanted, names(steps))
if (length(unknown) > 0) stop("Unknown step(s): ", paste(unknown, collapse = ", "), ". Steps: ", paste(names(steps), collapse = ", "))
for (s in names(steps)[names(steps) %in% wanted]) {
  message("\n== Step ", s, " ==")
  t0 <- Sys.time()
  steps[[s]](cfg)
  message(sprintf("   step %s: %.1f min", s, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
