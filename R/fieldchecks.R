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
  # newer {sf} turns an empty selection into a generic geometry column, which
  # QGIS cannot edit: keep it a point layer
  geometry <- st_sfc(st_point(c(0, 0)), crs = crs)[0]
  class(geometry) <- c("sfc_POINT", "sfc")
  st_sf(
    uuid = character(), oordeel = character(), opmerking = character(),
    foto = character(), datum = as.POSIXct(character(), tz = "UTC"),
    route = character(), profiel = character(), km = numeric(),
    controlepunt = character(),
    geometry = geometry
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

#' Bring field checks back from QField
#'
#' Reads every GeoPackage in `from` (for example the folder on Google Drive
#' where the phone shares its edited files; zip files there are unpacked
#' first) and converts what it finds to the
#' field-check layer:
#' - layer `veldcontroles`: taken as it is;
#' - layer `aantekeningen` (notes): verdict "opmerking", remark = title and note;
#' - layer `te_controleren`: check points with a verdict, remark or photo
#'   filled in (no verdict: "opmerking"); in older packages the ones with
#'   `gecontroleerd` ticked, as "prima om te lopen";
#' - layer `veldcontrole` (first local field package): status "in orde" becomes
#'   "prima om te lopen"; "probleem", or only a remark or photo, becomes
#'   "opmerking", because it does not say what is wrong with the path.
#'
#' Each source file becomes data/veldcontroles/import_<name>.gpkg, so importing
#' the same file again replaces it instead of adding duplicates. Photos the
#' records refer to (paths relative to the source folder, e.g. DCIM/...) are
#' copied along. Afterwards data/veldcontroles_status.csv is rewritten.
#'
#' @param cfg Settings from [eem_config()].
#' @param from Folder with the GeoPackages from the phone.
#' @return The merged field checks from [read_field_checks()], invisibly.
import_field_checks <- function(cfg = eem_config(), from = file.path(dirname(cfg$root), "veld", "terug")) {
  # a project folder shared from QField often arrives as a zip: unpack it next to it
  for (z in list.files(from, pattern = "\\.zip$", full.names = TRUE)) {
    utils::unzip(z, exdir = file.path(from, tools::file_path_sans_ext(basename(z))))
  }
  files <- list.files(from, pattern = "\\.gpkg$", full.names = TRUE, recursive = TRUE)
  if (length(files) == 0) {
    message("No GeoPackages in ", from)
    return(invisible(read_field_checks(cfg)))
  }
  dir.create(cfg$field_checks_dir, recursive = TRUE, showWarnings = FALSE)
  for (f in files) {
    x <- field_checks_from_gpkg(f, cfg$crs)
    # name after the path inside `from`, so files with the same name from different zips do not collide
    rel <- substring(normalizePath(f, winslash = "/"), nchar(normalizePath(from, winslash = "/")) + 2)
    stem <- gsub("[^A-Za-z0-9_-]+", "_", tools::file_path_sans_ext(rel))
    dest <- file.path(cfg$field_checks_dir, paste0("import_", stem, ".gpkg"))
    unlink(dest)
    st_write(x, dest, layer = "veldcontroles", quiet = TRUE)
    photos <- unique(discard(x$foto, \(p) is.na(p) || !nzchar(p)))
    for (p in photos) {
      src <- file.path(dirname(f), p)
      if (file.exists(src)) {
        dir.create(dirname(file.path(cfg$field_checks_dir, p)), recursive = TRUE, showWarnings = FALSE)
        file.copy(src, file.path(cfg$field_checks_dir, p), overwrite = TRUE)
      }
    }
    message(sprintf("%s: %d field checks, %d photos", basename(f), nrow(x), length(photos)))
  }
  checks <- read_field_checks(cfg)
  write_field_check_status(checks, cfg$field_checks_status)
  message(sprintf("-> %s (%d field checks)", cfg$field_checks_status, nrow(checks)))
  invisible(checks)
}

#' Field checks from one GeoPackage brought back from QField
#'
#' @param path GeoPackage.
#' @param crs Target CRS.
#' @return An sf with the columns of [empty_field_checks()].
field_checks_from_gpkg <- function(path, crs = 28992) {
  layers <- st_layers(path)$name
  rd <- \(layer) {
    x <- st_read(path, layer = layer, quiet = TRUE)
    st_geometry(x) <- "geometry"
    st_transform(x, crs)
  }
  col <- \(x, name, default = NA_character_) if (name %in% names(x)) x[[name]] else rep(default, nrow(x))
  as_time <- \(v) if (inherits(v, "POSIXct")) v else as.POSIXct(as.character(v), tz = "UTC")
  key <- \(x, layer) {
    xy <- st_coordinates(x)
    sprintf("%s_%s_%.0f_%.0f", layer, format(as_time(col(x, "datum")), "%Y%m%d%H%M%S"), xy[, 1], xy[, 2])
  }
  parts <- list()
  if ("veldcontroles" %in% layers) {
    x <- rd("veldcontroles")
    parts$v <- x |>
      mutate(uuid = coalesce(na_if(as.character(col(x, "uuid")), ""), key(x, "veldcontroles")))
  }
  if ("aantekeningen" %in% layers) {
    x <- rd("aantekeningen")
    if (nrow(x) > 0) {
      txt <- str_c(coalesce(col(x, "titel"), ""), ": ", coalesce(col(x, "notitie"), "")) |>
        str_remove("^: ") |>
        str_remove(": $")
      parts$a <- st_sf(
        uuid = key(x, "aantekening"), oordeel = "opmerking", opmerking = txt,
        foto = col(x, "foto"), datum = as_time(col(x, "datum")),
        geometry = st_geometry(x)
      )
    }
  }
  if ("te_controleren" %in% layers) {
    x <- rd("te_controleren")
    if ("oordeel" %in% names(x)) {
      filled <- \(v) !is.na(v) & nzchar(v)
      x <- x[filled(x$oordeel) | filled(x$opmerking) | filled(x$foto), ]
      if (nrow(x) > 0) {
        parts$t <- st_sf(
          uuid = x$id, oordeel = if_else(filled(x$oordeel), x$oordeel, "opmerking"),
          opmerking = x$opmerking, foto = x$foto,
          datum = coalesce(as_time(x$datum), as.POSIXct(file.mtime(path), tz = "UTC")),
          route = x$route, profiel = x$profiel, km = as.numeric(x$km), controlepunt = x$omschrijving,
          geometry = st_geometry(x)
        )
      }
    } else if ("gecontroleerd" %in% names(x)) {
      x <- x[x$gecontroleerd %in% c(TRUE, 1, "1", "true"), ]
      if (nrow(x) > 0) {
        parts$t <- st_sf(
          uuid = str_c("afgevinkt_", col(x, "profiel"), "_", col(x, "route"), "_", col(x, "km")),
          oordeel = "prima om te lopen", opmerking = col(x, "opmerking"), foto = NA_character_,
          datum = as.POSIXct(file.mtime(path), tz = "UTC"),
          route = col(x, "route"), profiel = col(x, "profiel"), km = as.numeric(col(x, "km")),
          controlepunt = col(x, "omschrijving"),
          geometry = st_geometry(x)
        )
      }
    }
  }
  if ("veldcontrole" %in% layers) {
    x <- rd("veldcontrole")
    filled <- \(v) !is.na(v) & nzchar(v)
    x <- x[x$status %in% c("in orde", "probleem") | filled(x$opmerking) | filled(x$foto), ]
    if (nrow(x) > 0) {
      problem <- x$status %in% "probleem"
      parts$c <- st_sf(
        uuid = str_c("veldcontrole_", x$profiel, "_", x$route, "_", x$km, "_", x$soort),
        oordeel = if_else(x$status %in% "in orde", "prima om te lopen", "opmerking"),
        opmerking = str_remove(str_c(if_else(problem, "Probleem: ", ""), coalesce(x$opmerking, "")), ": $"),
        foto = x$foto, datum = as.POSIXct(file.mtime(path), tz = "UTC"),
        route = x$route, profiel = x$profiel, km = as.numeric(x$km), controlepunt = x$omschrijving,
        geometry = st_geometry(x)
      )
    }
  }
  out <- bind_rows(c(list(empty_field_checks(crs)), unname(parts)))
  out[, names(empty_field_checks(crs))]
}

#' Check points as a form to fill in: one point per place
#'
#' Routes and profiles share long stretches, so the same crossing is listed up
#' to six times. Points of the same kind and text within `radius` metres
#' become one point; the other routes are listed in `ook_op`. Adds a stable
#' `id` (kind and place) and the empty columns `oordeel`, `opmerking`, `foto`
#' and `datum`, which [field_checks_from_gpkg()] reads back. Base R and {sf}
#' only, so the export in GitHub Actions can use it.
#'
#' @param points sf of check points in RD New with columns `route`, `profiel`,
#'   `km`, `soort` and `omschrijving`.
#' @param radius Distance (m).
#' @return An sf with one row per place.
check_point_form <- function(points, radius = 15) {
  nl <- \(v) format(v, decimal.mark = ",", trim = TRUE)
  points <- points[order(points$route, points$profiel != "water", points$km), ]
  # the km in the text of a BGT stretch differs per route
  text <- sub("km [0-9,]+ tot [0-9,]+ ", "", points$omschrijving)
  near <- sf::st_is_within_distance(points, points, radius)
  first <- rep(NA_integer_, nrow(points))
  for (i in seq_len(nrow(points))) {
    if (!is.na(first[i])) next
    same <- near[[i]]
    same <- same[is.na(first[same]) & points$soort[same] == points$soort[i] & text[same] == text[i]]
    first[same] <- i
  }
  here <- sprintf("%s (%s) km %s", points$route, points$profiel, vapply(points$km, nl, character(1)))
  out <- points[unique(first), ]
  out$ook_op <- vapply(unique(first), \(i) {
    paste(setdiff(here[first == i], here[i]), collapse = "; ")
  }, character(1))
  xy <- sf::st_coordinates(out)
  out$id <- make.unique(sprintf("controle_%s_%.0f_%.0f", gsub(" ", "_", out$soort), xy[, 1], xy[, 2]), sep = "_")
  out$oordeel <- NA_character_
  out$opmerking <- NA_character_
  out$foto <- NA_character_
  out$datum <- as.POSIXct(rep(NA_real_, nrow(out)), origin = "1970-01-01", tz = "UTC")
  out
}
