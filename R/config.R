# Shared settings for the Eemwandeling map pipeline (R port of scripts/config.py).
#
# Every step script loads all files in R/ with `source("R/load.R")` (see
# scripts/), so these objects are available everywhere. Paths are relative to
# the repository root, found by [repo_root()].

#' Locate the repository root
#'
#' Walks up from the script that is running (with `Rscript`) or from the
#' working directory until it finds the folder that holds `R/config.R`.
#'
#' @return Absolute path of the repository root.
repo_root <- function() {
  arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
  start <- if (length(arg) > 0) dirname(normalizePath(sub("^--file=", "", arg[1]))) else getwd()
  dir <- normalizePath(start)
  repeat {
    if (file.exists(file.path(dir, "R", "config.R"))) {
      return(dir)
    }
    parent <- dirname(dir)
    if (parent == dir) {
      stop("Repository root not found: run the scripts from inside the eemwandeling folder.")
    }
    dir <- parent
  }
}

#' Pipeline settings
#'
#' One list with all paths and parameters, so the step functions take no
#' hidden global state apart from this object.
#'
#' @param root Repository root.
#' @return A named list.
eem_config <- function(root = repo_root()) {
  list(
    root = root,
    data = file.path(root, "data"), # hand-made input tables (stops, rwzi names)
    raw = file.path(root, "data", "raw"), # downloads (steps 01, 02b, 03c)
    work = file.path(root, "work"), # intermediate files
    out = file.path(root, "output"), # deliverables (GeoPackage, GeoTIFF, GPX, CSV)
    web = file.path(root, "web"), # web map template and its data
    # field checks filled in QGIS/QField; never overwritten by the pipeline and
    # kept out of git (remarks and photos can be about people or private land)
    field_checks_dir = file.path(root, "data", "veldcontroles"),
    # public summary of the field checks (verdict, date, place; no remarks or photos)
    field_checks_status = file.path(root, "data", "veldcontroles_status.csv"),
    field_check_radius_m = 30, # a field check belongs to the nearest path/check point within this distance
    field_check_penalty = 1000, # cost factor for paths judged not walkable

    crs = 28992, # RD New
    bbox_wgs84 = c(5.28, 51.94, 5.78, 52.33), # lon/lat: Gelderse Vallei to Eemmeer
    bbox_ref_wgs84 = c(5.15, 51.92, 5.85, 52.38), # wider frame for main roads, railways, names
    ahn_bbox_rd = c(128000, 430000, 198000, 497000), # wide around the routes
    ahn_res = 25, # metres; PDOK resamples dtm_05m on request

    pdok_top10nl = "https://api.pdok.nl/brt/top10nl/ogc/v1/collections/",
    pdok_bgt = "https://api.pdok.nl/lv/bgt/ogc/v1/collections/",
    pdok_ahn_wcs = "https://service.pdok.nl/rws/ahn/wcs/v1_0",
    overpass = "https://overpass-api.de/api/interpreter",
    user_agent = "eemwandeling-kaart/1.0",

    # Waterways of the Eem system (TOP10NL name -> display name)
    eem_systeem = c(
      "Eem" = "Eem",
      "Valleikanaal" = "Valleikanaal",
      "Valleikanaal|Bisschop Davidsgrift" = "Valleikanaal",
      "Woudenbergsche Grift" = "Woudenbergse Grift",
      "Heiligenbergerbeek" = "Heiligenbergerbeek",
      "Lunterse Beek" = "Lunterse Beek",
      "Barneveldsche Beek" = "Barneveldse Beek",
      "Kleine Barneveldsche Beek" = "Kleine Barneveldse Beek",
      "Esvelderbeek" = "Esvelderbeek",
      "Hoevelakensche Beek" = "Hoevelakense Beek",
      "Groote Valksche Beek" = "Grote Valkse Beek",
      "Kleine Valksche Beek" = "Kleine Valkse Beek",
      "Valksche Beek" = "Valkse Beek",
      "Moorsterbeek" = "Moorsterbeek",
      "Modderbeek" = "Modderbeek",
      "Zijdewetering" = "Zijdewetering",
      "Nederwoudsche Beek" = "Nederwoudse Beek",
      "Heigraaf" = "Heigraaf",
      "Eemmeer" = "Eemmeer",
      "Eemnesservaart" = "Eemnesservaart"
    ),
    # waters left out of the "distance to the water" (too wide, not walked along)
    water_excluded = c("Eemmeer", "Eemnesservaart"),

    # Routes: stops with route code L, V or H, followed by the common Eem part (E)
    routes = c(
      L = "Route Lunterse Beek (start Lunteren)",
      V = "Route Valkse Beek (start Wekerom)",
      H = "Route Woudenbergse Grift en Heiligenbergerbeek (start Veenendaal)"
    ),
    gpx_names = c(L = "Lunterse_Beek", V = "Valkse_Beek", H = "Grift_Heiligenbergerbeek"),

    water_pull_scale_m = 60, # distance scale of the pull towards the water
    corridor_m = 500, # elevation shown strongest within this distance of the Eem system
    outside_opacity = 0.95, # elevation opacity outside that corridor; 0 = valley only
    paden_buffer_m = 1500, # paths within this distance of a route go into the GeoPackage
    osm_buffer_m = 3000, # OSM paths are downloaded within this distance of the stop-to-stop lines

    # Network for routing: "wegen_osm" (OpenStreetMap, step 02b) or "wegen" (TOP10NL)
    network_layer = "wegen_osm",

    # Two route profiles. Factors per road class (lower = preferred); pull = how
    # strongly the route is drawn to the water; wandelroute = factor on marked
    # walking routes (Klompenpaden, streekpaden).
    profiles = list(
      water = list(
        name = "dicht bij het water",
        factor = c(
          onverhard = 0.85, voetpad = 0.85, fietspad = 1.0, straat = 1.3, overig = 1.1,
          `lokale weg` = 1.6, `regionale weg` = 4.0, busverkeer = 3.0
        ),
        pull = 0.9,
        wandelroute = 0.85
      ),
      onverhard = list(
        name = "zo veel mogelijk onverhard",
        factor = c(
          onverhard = 0.45, voetpad = 0.8, fietspad = 2.2, straat = 2.2, overig = 1.7,
          `lokale weg` = 3.0, `regionale weg` = 7.0, busverkeer = 5.0
        ),
        pull = 0.3,
        wandelroute = 0.75
      )
    ),

    bgt_step_m = 10, # step 03c: one BGT check every 10 m
    bgt_tile_deg = 0.006,
    bgt_buffer_m = 40
  )
}

#' Create the output folders of the pipeline
#'
#' @param cfg Settings from [eem_config()].
#' @return `cfg`, invisibly.
ensure_dirs <- function(cfg) {
  for (d in c(cfg$raw, cfg$work, cfg$out, cfg$web)) {
    dir.create(d, recursive = TRUE, showWarnings = FALSE)
  }
  invisible(cfg)
}
