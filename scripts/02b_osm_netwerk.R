# Step 02b: OSM walking network and hiking routes (downloads from Overpass when missing).
# Run from anywhere inside the repository: Rscript scripts/02b_osm_netwerk.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_osm_network(eem_config(eem_root))
