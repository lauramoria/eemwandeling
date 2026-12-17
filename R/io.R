# Small input/output helpers shared by the steps.

#' Read a GeoPackage or GeoJSON layer with a geometry column named `geometry`
#'
#' @param path Path of the file.
#' @param layer Layer name (`NULL` for single-layer files such as GeoJSON).
#' @param ... Passed on to [sf::st_read()], e.g. `wkt_filter`.
#' @return An sf object.
read_layer <- function(path, layer = NULL, ...) {
  x <- if (is.null(layer)) st_read(path, quiet = TRUE, ...) else st_read(path, layer = layer, quiet = TRUE, ...)
  st_set_geometry(x, "geometry")
}

#' Does a GeoPackage hold a layer?
#'
#' @param path GeoPackage path.
#' @param layer Layer name.
#' @return `TRUE` or `FALSE`.
has_layer <- function(path, layer) {
  file.exists(path) && layer %in% st_layers(path)$name
}

#' Write an sf object as a GeoPackage layer, replacing the layer if it exists
#'
#' @param x sf object.
#' @param path GeoPackage path.
#' @param layer Layer name.
#' @return `x`, invisibly.
write_layer <- function(x, path, layer) {
  if (has_layer(path, layer)) {
    st_delete(path, layer = layer, quiet = TRUE)
  }
  st_write(x, path, layer = layer, driver = "GPKG", quiet = TRUE)
  invisible(x)
}

#' Write a data frame as UTF-8 CSV with empty strings for missing values
#'
#' @param x Data frame.
#' @param path Output path.
#' @return `x`, invisibly.
write_table <- function(x, path) {
  write_csv(x, path, na = "")
  invisible(x)
}

#' Round like numpy and pandas
#'
#' `numpy.round(x, d)` scales by 10^d and rounds half to even; base R's
#' `round()` instead looks for the nearest decimal representation, which can
#' differ in the last digit for values such as 0.15. Used where the Python
#' version rounded with numpy, so the tables match.
#'
#' @param x Numeric vector.
#' @param digits Decimals.
#' @return Rounded numbers.
np_round <- function(x, digits = 0) {
  round(x * 10^digits) / 10^digits
}

#' Format a number the Dutch way with one decimal (comma as decimal mark)
#'
#' @param x Numeric vector.
#' @return Character vector, e.g. `"12,3"`.
nl_num <- function(x) {
  str_replace(sprintf("%.1f", x), fixed("."), ",")
}

#' Escape text for XML and HTML
#'
#' @param s Character vector.
#' @return Escaped character vector; `NA` becomes `""`.
xml_escape <- function(s) {
  s |>
    as.character() |>
    coalesce("") |>
    str_replace_all("&", "&amp;") |>
    str_replace_all("<", "&lt;") |>
    str_replace_all(">", "&gt;")
}

#' GET a URL with retries and parse the JSON body
#'
#' @param url URL.
#' @param cfg Settings from [eem_config()] (for the user agent).
#' @param simplify Passed to [jsonlite::fromJSON()] as `simplifyVector`.
#' @return The parsed JSON.
get_json <- function(url, cfg, simplify = FALSE) {
  resp <- httr2::request(url) |>
    httr2::req_user_agent(cfg$user_agent) |>
    httr2::req_timeout(300) |>
    httr2::req_retry(max_tries = 4, backoff = \(i) 3 * i) |>
    httr2::req_perform()
  jsonlite::fromJSON(httr2::resp_body_string(resp), simplifyVector = simplify)
}

#' Write a list of GeoJSON features as a FeatureCollection
#'
#' @param features List of features (as parsed with `simplifyVector = FALSE`).
#' @param path Output path.
#' @return `path`, invisibly.
write_feature_collection <- function(features, path) {
  fc <- list(type = "FeatureCollection", features = features)
  jsonlite::write_json(fc, path, auto_unbox = TRUE, digits = I(17), null = "null", na = "null")
  invisible(path)
}
