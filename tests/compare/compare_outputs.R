# Compare the outputs of two runs of the pipeline, e.g. the Python and the R
# version, file by file:
#   Rscript tests/compare/compare_outputs.R <dir_a> <dir_b> [tolerance]
#
# Both folders are repository roots (with output/, work/, web/). Tables are
# compared cell by cell (numbers within `tolerance`), GPX files point by point,
# GeoPackage layers on row count, columns, total length/area and, per row,
# geometry (Hausdorff distance). Prints one line per file and a summary; exits
# with status 1 when something differs.

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(readr)
  library(purrr)
})

#' Compare two data frames cell by cell
#'
#' @param a,b Data frames.
#' @param tol Numeric tolerance.
#' @return Character vector of differences (empty when equal).
compare_tables <- function(a, b, tol) {
  msg <- character()
  if (!setequal(names(a), names(b))) {
    msg <- c(msg, sprintf(
      "columns differ: only in a: %s; only in b: %s",
      paste(setdiff(names(a), names(b)), collapse = ","), paste(setdiff(names(b), names(a)), collapse = ",")
    ))
  }
  if (nrow(a) != nrow(b)) {
    return(c(msg, sprintf("rows differ: %d vs %d", nrow(a), nrow(b))))
  }
  for (col in intersect(names(a), names(b))) {
    x <- a[[col]]
    y <- b[[col]]
    if (is.numeric(x) && is.numeric(y)) {
      bad <- which(xor(is.na(x), is.na(y)) | (!is.na(x) & !is.na(y) & abs(x - y) > tol))
    } else {
      x <- dplyr::coalesce(as.character(x), "")
      y <- dplyr::coalesce(as.character(y), "")
      num <- suppressWarnings(!is.na(as.numeric(x)) & !is.na(as.numeric(y)))
      bad <- which(ifelse(num, abs(suppressWarnings(as.numeric(x) - as.numeric(y))) > tol, x != y))
    }
    if (length(bad) > 0) {
      msg <- c(msg, sprintf(
        "%s: %d cells differ (first row %d: %s vs %s)", col, length(bad), bad[1],
        format(a[[col]][bad[1]]), format(b[[col]][bad[1]])
      ))
    }
  }
  msg
}

#' Track points of a GPX file
#'
#' @param path GPX file.
#' @return Numeric matrix with columns lat, lon.
gpx_points <- function(path) {
  txt <- read_file(path)
  m <- regmatches(txt, gregexpr('<trkpt lat="([-0-9.]+)" lon="([-0-9.]+)"', txt))[[1]]
  cbind(
    lat = as.numeric(sub('.*lat="([-0-9.]+)".*', "\\1", m)),
    lon = as.numeric(sub('.*lon="([-0-9.]+)".*', "\\1", m))
  )
}

#' Compare two GeoPackages layer by layer
#'
#' @param a,b Paths.
#' @param tol Tolerance in metres for geometries.
#' @return Character vector of differences.
compare_gpkg <- function(a, b, tol) {
  la <- st_layers(a)$name
  lb <- st_layers(b)$name
  msg <- character()
  if (!setequal(la, lb)) {
    msg <- c(msg, sprintf(
      "layers only in a: %s; only in b: %s",
      paste(setdiff(la, lb), collapse = ","), paste(setdiff(lb, la), collapse = ",")
    ))
  }
  for (l in intersect(la, lb)) {
    xa <- st_read(a, l, quiet = TRUE)
    xb <- st_read(b, l, quiet = TRUE)
    d <- compare_tables(st_drop_geometry(xa), st_drop_geometry(xb), 0.051)
    if (nrow(xa) == nrow(xb) && nrow(xa) > 0) {
      # large layers: compare a sample of rows (and the total length/area below)
      rows <- if (nrow(xa) > 2000) sort(sample.int(nrow(xa), 2000)) else seq_len(nrow(xa))
      size <- \(x) sum(as.numeric(if (all(st_dimension(x) == 1)) st_length(x) else if (all(st_dimension(x) == 2)) st_area(x) else 0))
      sa <- size(xa)
      sb <- size(xb)
      if (abs(sa - sb) > max(1, 1e-6 * sa)) d <- c(d, sprintf("total length/area: %.1f vs %.1f", sa, sb))
      h <- map_dbl(rows, \(i) {
        ga <- st_geometry(xa)[i]
        gb <- st_geometry(xb)[i]
        if (st_is_empty(ga) && st_is_empty(gb)) 0 else as.numeric(st_distance(ga, gb, which = "Hausdorff"))
      })
      # discrete Hausdorff can flag identical polygons whose rings start at
      # another vertex: accept those when their symmetric difference is ~empty
      for (i in rows[h > tol]) {
        if (all(st_dimension(st_geometry(xa)[i]) == 2)) {
          sd <- st_sym_difference(st_geometry(xa)[i], st_geometry(xb)[i])
          if (length(sd) == 0 || sum(as.numeric(st_area(sd))) < 1) h[match(i, rows)] <- 0
        }
      }
      if (any(h > tol)) {
        d <- c(d, sprintf("geometry: %d of %d (sampled) rows further apart than %g m (max %.1f m)", sum(h > tol), length(h), tol, max(h)))
      }
    }
    if (length(d)) msg <- c(msg, paste0("[", l, "] ", d))
  }
  msg
}

#' Compare all outputs of two pipeline runs
#'
#' @param a,b Repository roots.
#' @param tol Numeric tolerance for tables and rasters.
#' @return `TRUE` when everything matches, invisibly.
compare_dirs <- function(a, b, tol = 0.051) {
  set.seed(1)
  files <- c(
    list.files(file.path(a, "output"), full.names = FALSE) |> (\(f) file.path("output", f))(),
    file.path("work", c("lagen.gpkg", "routes.gpkg"))
  )
  files <- files[file.exists(file.path(a, files))]
  ok <- TRUE
  for (f in files) {
    fa <- file.path(a, f)
    fb <- file.path(b, f)
    if (!file.exists(fb)) {
      cat(sprintf("MISSING  %s (not in b)\n", f))
      ok <- FALSE
      next
    }
    ext <- tolower(tools::file_ext(f))
    d <- switch(ext,
      csv = compare_tables(read_csv(fa, show_col_types = FALSE), read_csv(fb, show_col_types = FALSE), tol),
      gpx = {
        pa <- gpx_points(fa)
        pb <- gpx_points(fb)
        if (nrow(pa) != nrow(pb)) sprintf("track points: %d vs %d", nrow(pa), nrow(pb)) else if (max(abs(pa - pb)) > 2e-6) sprintf("track points differ, max %.6f deg", max(abs(pa - pb))) else character()
      },
      gpkg = compare_gpkg(fa, fb, 0.5),
      tif = {
        ra <- terra::rast(fa)
        rb <- terra::rast(fb)
        dv <- terra::global(abs(ra - rb), "max", na.rm = TRUE)[, 1]
        if (any(dv > tol)) sprintf("max cell difference per band: %s", paste(round(dv, 3), collapse = ", ")) else character()
      },
      if (identical(unname(tools::md5sum(fa)), unname(tools::md5sum(fb)))) character() else "content differs"
    )
    if (length(d)) {
      ok <- FALSE
      cat(sprintf("DIFFERS  %s\n", f), paste0("         ", d, "\n"), sep = "")
    } else {
      cat(sprintf("SAME     %s\n", f))
    }
  }
  invisible(ok)
}

if (sys.nframe() == 0) {
  args <- commandArgs(TRUE)
  tol <- if (length(args) >= 3) as.numeric(args[3]) else 0.051
  ok <- compare_dirs(args[1], args[2], tol)
  if (!ok) quit(status = 1)
}
