# Step 08: one stand-alone HTML file with map, data and Leaflet -> output/Eemwandeling_kaart.html.
# Run from anywhere inside the repository: Rscript scripts/08_standalone_html.R
# Needs only base R, jsonlite and base64enc (this step also runs in the GitHub Action).
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "config.R"))
source(file.path(eem_root, "R", "standalone.R"))
step_standalone(eem_config(eem_root))
