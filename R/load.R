# Loads the packages and all helper files of the pipeline. To try one function
# in an R session, with the repository as working directory:
#   source("R/load.R")
#   step_print(eem_config(), "wandelkaart", codes = "L")
# To run a step: Rscript scripts/run_pipeline.R 06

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
