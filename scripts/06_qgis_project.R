# Step 06: QGIS/QField project (template qgis/Eemwandeling.qgs) -> output/Eemwandeling.qgz.
# Run from anywhere inside the repository: Rscript scripts/06_qgis_project.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_qgis_project(eem_config(eem_root))
