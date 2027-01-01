# Step 20: page for walkers (record a walk, place remarks) -> output/onderweg/.
# Run from anywhere inside the repository: Rscript scripts/20_onderweg.R
# Needs only base R and jsonlite (this step also runs in the GitHub Action).
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "onderweg.R"))
step_onderweg(file.path(eem_root, "web"), file.path(eem_root, "output", "onderweg"))
