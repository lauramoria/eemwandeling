# Step 01: download TOP10NL (OGC API) and AHN (WCS) from PDOK -> data/raw (5-15 min).
# Run from anywhere inside the repository: Rscript scripts/01_download_pdok.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_download_pdok(eem_config(eem_root))
