# Step 07: data for the web map -> web/data.json, web/top10.json, web/relief.webp.
# Run from anywhere inside the repository: Rscript scripts/07_webkaart.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_webmap(eem_config(eem_root))
