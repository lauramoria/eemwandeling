# Step 03c: every 10 m of the routes checked against the BGT (downloads from PDOK when missing, ~18 min).
# Run from anywhere inside the repository: Rscript scripts/03c_bgt_controle.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_bgt_check(eem_config(eem_root))
