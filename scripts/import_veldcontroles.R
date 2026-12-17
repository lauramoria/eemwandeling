# Bring field checks from QField back into the pipeline.
#
#   Rscript scripts/import_veldcontroles.R [folder]
#
# folder: where the phone shared its edited GeoPackage(s), default
# ../veld/terug next to the repository folder. Remarks and photos go to
# data/veldcontroles/ (local, not in git); verdict, date, place and route km go
# to data/veldcontroles_status.csv (in git). See README, "Veldcontroles".
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
cfg <- eem_config(eem_root)
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0) {
  import_field_checks(cfg, args[[1]])
} else {
  import_field_checks(cfg)
}
