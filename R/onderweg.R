# Step 20: the page for walkers (record a walk, place remarks) as a folder for
# GitHub Pages: output/onderweg/.
#
# Inputs : web/onderweg/, web/lib/leaflet.{js,css}, web/data.json
# Output : output/onderweg/ with a small data.json: route ideas, stops and the
#          background tiles that the page stores for use without reception.
#
# Uses only base R and {jsonlite}, so the GitHub Action needs no spatial
# packages for this step.

#' Web map tiles that cover points
#'
#' @param lon,lat Coordinates (WGS84).
#' @param zoom Zoom levels.
#' @param margin Extra tiles on every side.
#' @return Character vector "z/x/y" without duplicates.
tiles_around <- function(lon, lat, zoom, margin = 1L) {
  steps <- expand.grid(dx = -margin:margin, dy = -margin:margin)
  tiles <- lapply(zoom, function(z) {
    n <- 2^z
    rad <- lat * pi / 180
    x <- floor((lon + 180) / 360 * n)
    y <- floor((1 - asinh(tan(rad)) / pi) / 2 * n)
    xy <- unique(data.frame(x = x, y = y))
    paste(
      z, outer(xy$x, steps$dx, `+`),
      outer(xy$y, steps$dy, `+`),
      sep = "/"
    )
  })
  unique(unlist(tiles))
}

#' Coordinate pairs of a GeoJSON geometry, at any nesting depth
#'
#' @param coordinates The `coordinates` element, read without simplifying.
#' @return Matrix with columns lon and lat.
geojson_points <- function(coordinates) {
  matrix(unlist(coordinates), ncol = 2, byrow = TRUE, dimnames = list(NULL, c("lon", "lat")))
}

#' Data for the walkers' page
#'
#' @param data Contents of web/data.json, read with `simplifyVector = FALSE`.
#' @param profile Route profile to show.
#' @param brook Brook along which background tiles are stored.
#' @param zoom Zoom levels of the stored tiles.
#' @return List with `routes`, `stops` and `tegels`.
onderweg_data <- function(data, profile = "onverhard", brook = "Barneveldse Beek", zoom = 12:16) {
  routes <- Filter(function(f) f$properties$profiel == profile, data$routes$features)
  brooks <- Filter(function(f) f$properties$naam == brook, data$kern_v$features)
  if (!length(brooks)) stop("Brook not found in data.json: ", brook)
  points <- do.call(rbind, lapply(brooks, function(f) geojson_points(f$geometry$coordinates)))
  list(
    routes = lapply(routes, function(f) {
      list(
        route = f$properties$route, naam = f$properties$naam,
        punten = lapply(f$geometry$coordinates, function(p) c(p[[2]], p[[1]]))
      )
    }),
    stops = lapply(data$stops$features, function(f) {
      list(
        id = f$properties$id, naam = f$properties$naam, verhaal = f$properties$verhaal,
        lat = f$geometry$coordinates[[2]], lon = f$geometry$coordinates[[1]]
      )
    }),
    tegels = tiles_around(points[, "lon"], points[, "lat"], zoom)
  )
}

#' Step 20: build the walkers' page
#'
#' @param web Folder web/.
#' @param out Output folder.
#' @return `out`, invisibly.
step_onderweg <- function(web, out) {
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  files <- c(
    list.files(file.path(web, "onderweg"), full.names = TRUE),
    file.path(web, "lib", c("leaflet.js", "leaflet.css"))
  )
  stopifnot(all(file.copy(files, out, overwrite = TRUE)))
  data <- onderweg_data(jsonlite::fromJSON(file.path(web, "data.json"), simplifyVector = FALSE))
  writeLines(
    jsonlite::toJSON(data, auto_unbox = TRUE, digits = NA),
    file.path(out, "data.json"), useBytes = TRUE
  )
  message("onderweg: ", length(data$tegels), " background tiles to store")
  invisible(out)
}
