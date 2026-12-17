# Step 09: route document -> output/Eemwandeling_routeopties.md and .docx (pandoc).
# Run from anywhere inside the repository: Rscript scripts/09_document.R
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
step_document(eem_config(eem_root))
