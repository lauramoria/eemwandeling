# Loads the packages and all helper files of the pipeline. Every step script
# starts with:
#   source(file.path(<repo root>, "R", "load.R"))
# (see the top of scripts/01_download_pdok.R for the snippet that finds the root).

suppressPackageStartupMessages({
  library(sf)
  library(sfnetworks)
  library(dplyr)
  library(tidyr)
  library(purrr)
  library(readr)
  library(stringr)
  library(tibble)
})

local({
  here <- if (exists("eem_root", inherits = TRUE)) file.path(eem_root, "R") else "R"
  files <- list.files(here, pattern = "\\.R$", full.names = TRUE)
  files <- files[basename(files) != "load.R"]
  for (f in files) source(f, local = globalenv(), encoding = "UTF-8")
})
