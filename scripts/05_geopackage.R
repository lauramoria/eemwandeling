# Step 05: everything in one GeoPackage for QGIS/QField -> output/Eemwandeling_kaartlagen.gpkg.
# Run from anywhere inside the repository: Rscript scripts/05_geopackage.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_geopackage(eem_config(eem_root))
