# Field checks: verdicts on paths and check points, filled in QGIS or QField.
#
# They live in data/veldcontroles/*.gpkg (layer `veldcontroles`), which the
# pipeline never overwrites, so they survive every new version of the map.
# Step 03 reads them: paths judged not walkable get a high cost so the router
# avoids them, and check points judged fine drop off the list "Te controleren".
# A public summary without remarks or photos goes to data/veldcontroles_status.csv.

#' Verdicts that can be chosen in the field form
#'
#' @return Character vector, in form order.
field_check_choices <- function() {
  c(
    "prima om te lopen",
    "alternatieve route zoeken",
    "niet begaanbaar",
    "geen toegang (priv\u00e9)",
    "nog niet bekeken",
    "opmerking"
  )
}

#' Verdicts that make the router avoid a path
#'
#' @return Character vector.
field_check_avoid <- function() {
  c("alternatieve route zoeken", "niet begaanbaar", "geen toegang (priv\u00e9)")
}

#' Empty field-check layer with the fixed set of fields
#'
#' @param crs Coordinate reference system.
#' @return An sf with zero rows.
empty_field_checks <- function(crs = 28992) {
  st_sf(
    uuid = character(), oordeel = character(), opmerking = character(),
    foto = character(), datum = as.POSIXct(character(), tz = "UTC"),
    route = character(), profiel = character(), km = numeric(),
    controlepunt = character(),
    geometry = st_sfc(st_point(c(0, 0)), crs = crs)[0]
  )
}

#' Create the field-check GeoPackage when the folder has none yet
#'
#' @param cfg Settings from [eem_config()].
#' @return Path of data/veldcontroles/veldcontroles.gpkg, invisibly.
ensure_field_checks <- function(cfg = eem_config()) {
  dir.create(cfg$field_checks_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(cfg$field_checks_dir, "veldcontroles.gpkg")
  if (!file.exists(path)) {
    st_write(empty_field_checks(cfg$crs), path, layer = "veldcontroles", quiet = TRUE)
    message("-> new, empty ", path)
  }
  invisible(path)
}

#' Read all field checks
#'
#' Reads layer `veldcontroles` from every GeoPackage in data/veldcontroles/
#' (for example copies brought back from different phones) and the public
#' summary data/veldcontroles_status.csv. The same check (same `uuid`) found
#' more than once is kept once, with the latest date; checks without a
#' verdict are dropped.
#'
#' @param cfg Settings from [eem_config()].
#' @return An sf of points in `cfg$crs`, possibly with zero rows.
read_field_checks <- function(cfg = eem_config()) {
  files <- list.files(cfg$field_checks_dir, pattern = "\\.gpkg$", full.names = TRUE)
  from_gpkg <- map(files, \(f) {
    if (!"veldcontroles" %in% st_layers(f)$name) {
      return(NULL)
    }
    x <- st_read(f, layer = "veldcontroles", quiet = TRUE)
    if (nrow(x) == 0) {
      return(NULL)
    }
    st_geometry(x) <- "geometry"
    x |>
      st_transform(cfg$crs) |>
      mutate(across(any_of(c("uuid", "oordeel", "opmerking", "foto", "route", "profiel", "controlepunt")), as.character))
  })
  from_csv <- if (file.exists(cfg$field_checks_status)) {
    read_csv(cfg$field_checks_status, show_col_types = FALSE, col_types = readr::cols(.default = "c")) |>
      mutate(datum = as.POSIXct(datum, tz = "UTC"), km = as.numeric(km)) |>
      st_as_sf(coords = c("x_rd", "y_rd"), crs = cfg$crs)
  }
  all <- compact(c(from_gpkg, list(from_csv)))
  if (length(all) == 0) {
    return(empty_field_checks(cfg$crs))
  }
  x <- bind_rows(all) |>
    filter(!is.na(oordeel), nzchar(oordeel))
  # checks made without the QGIS form may lack a uuid: key them by place and verdict
  xy <- st_coordinates(x)
  key <- coalesce(
    na_if(x$uuid, ""),
    sprintf("%.0f_%.0f_%s", xy[, 1], xy[, 2], x$oordeel)
  )
  x |>
    mutate(.key = key) |>
    arrange(desc(datum)) |>
    distinct(.key, .keep_all = TRUE) |>
    select(-.key) |>
    arrange(datum)
}

#' Write the public summary of the field checks
#'
#' Only uuid, date, verdict, place (rounded to 1 m) and route km; no remarks
#' or photos.
#'
#' @param checks Field checks from [read_field_checks()].
#' @param path Output CSV.
#' @return `path`, invisibly.
write_field_check_status <- function(checks, path) {
  if (nrow(checks) == 0) {
    return(invisible(path))
  }
  xy <- st_coordinates(checks)
  checks |>
    st_drop_geometry() |>
    transmute(
      uuid, datum = format(datum, "%Y-%m-%d %H:%M:%S"), oordeel, route, profiel, km,
      x_rd = round(xy[, 1]), y_rd = round(xy[, 2])
    ) |>
    write_csv(path, na = "")
  invisible(path)
}

#' Road segments to avoid because of field checks
#'
#' Each check with a verdict from [field_check_avoid()] marks the nearest
#' segment, if it lies within `radius` metres. The latest verdict at a place
#' counts: a later "prima om te lopen" within `radius` lifts it again.
#'
#' @param wegen sf of road segments.
#' @param checks Field checks from [read_field_checks()].
#' @param radius Maximum distance (m) from check to segment.
#' @return Integer row indices in `wegen`.
avoid_segments <- function(wegen, checks, radius = 30) {
  latest <- latest_per_place(checks, radius)
  bad <- latest[latest$oordeel %in% field_check_avoid(), ]
  if (nrow(bad) == 0) {
    return(integer(0))
  }
  near <- st_nearest_feature(bad, wegen)
  d <- as.numeric(st_distance(bad, wegen[near, ], by_element = TRUE))
  sort(unique(near[d <= radius]))
}

#' Keep only the latest verdict among checks close together
#'
#' @param checks Field checks (sorted or not).
#' @param radius Distance (m) within which checks count as the same place.
#' @return The subset of `checks` that is not superseded by a later check.
latest_per_place <- function(checks, radius = 30) {
  checks <- checks |>
    filter(oordeel != "opmerking", oordeel != "nog niet bekeken") |>
    arrange(desc(datum))
  if (nrow(checks) < 2) {
    return(checks)
  }
  near <- st_is_within_distance(checks, checks, radius)
  keep <- map_lgl(seq_len(nrow(checks)), \(i) all(near[[i]] >= i))
  checks[keep, ]
}

#' Add the field verdicts to the check points of the routes
#'
#' Each check point gets the latest verdict within `radius` metres (columns
#' `veldoordeel` and `velddatum`); points judged "prima om te lopen" are
#' dropped from the list.
#'
#' @param points sf of check points (step 03, layer `controlepunten`).
#' @param checks Field checks from [read_field_checks()].
#' @param radius Distance (m).
#' @return `points` with two extra columns and without the points that are fine.
annotate_check_points <- function(points, checks, radius = 30) {
  points$veldoordeel <- NA_character_
  points$velddatum <- NA_character_
  latest <- latest_per_place(checks, radius)
  if (nrow(latest) == 0 || nrow(points) == 0) {
    return(points)
  }
  near <- st_is_within_distance(points, latest, radius)
  for (i in seq_len(nrow(points))) {
    j <- near[[i]]
    if (length(j) == 0) next
    j <- j[which.max(latest$datum[j])]
    points$veldoordeel[i] <- latest$oordeel[j]
    points$velddatum[i] <- format(latest$datum[j], "%Y-%m-%d")
  }
  points |> filter(!veldoordeel %in% "prima om te lopen")
}
