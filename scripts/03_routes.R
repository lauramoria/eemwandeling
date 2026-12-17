# Step 03: routes along the water through the stops -> work/routes.gpkg, GPX, comparison table.
# Run from anywhere inside the repository: Rscript scripts/03_routes.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_routes(eem_config(eem_root))
