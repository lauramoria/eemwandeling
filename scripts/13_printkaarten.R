# Step 13: maps to print (A4 walking map and A0 poster) -> output/print/
# Run from anywhere inside the repository, after steps 03, 07 and 11:
#   Rscript scripts/13_printkaarten.R                     # everything, route V, poster on the REM
#   Rscript scripts/13_printkaarten.R vergelijking        # the backgrounds side by side
#   Rscript scripts/13_printkaarten.R wandelkaart L V H   # walking maps of these routes
#   Rscript scripts/13_printkaarten.R a0 ahn              # poster on another background
#                                                         # (ahn, rem, rem_ahn or patroon)
eem_root <- local({
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  d <- if (length(a)) dirname(normalizePath(sub("^--file=", "", a[1]))) else getwd()
  while (!file.exists(file.path(d, "R", "config.R")) && dirname(d) != d) d <- dirname(d)
  d
})
source(file.path(eem_root, "R", "load.R"))
local({
  args <- commandArgs(TRUE)
  parts <- c("vergelijking", "wandelkaart", "a0")
  pick <- \(options, default) if (any(args %in% options)) intersect(args, options) else default
  step_print(
    eem_config(eem_root),
    what = pick(parts, parts),
    codes = pick(c("L", "V", "H"), "V"),
    background = pick(names(print_themes()), "rem")[1]
  )
})
