# Checks on the hand-made tables in data/ and the web map data in web/.
#
# Run from the repository root:
#   Rscript tests/check_data.R
#
# Exits with status 1 and lists every problem when a check fails, so it can
# run in GitHub Actions on every push and pull request. Needs only base R and
# jsonlite.

# Map area, same values as scripts/config.py (AHN_BBOX_RD and BBOX_WGS84).
bbox_rd <- c(xmin = 128000, ymin = 430000, xmax = 198000, ymax = 497000)
bbox_wgs84 <- c(xmin = 5.28, ymin = 51.94, xmax = 5.78, ymax = 52.33)

route_codes <- c("E", "L", "V", "H")

problems <- character()

#' Record a problem when a check fails
#'
#' @param ok Logical vector; `FALSE` or `NA` marks a failing row.
#' @param message Text describing the check.
#' @param labels Optional row labels (for example stop ids) shown with the
#'   failing rows.
#' @return Nothing; adds to `problems` in the global environment.
check <- function(ok, message, labels = NULL) {
  bad <- is.na(ok) | !ok
  if (any(bad)) {
    detail <- if (!is.null(labels)) {
      paste0(" (", paste(labels[bad], collapse = ", "), ")")
    } else {
      ""
    }
    problems <<- c(problems, paste0(message, detail))
  }
  invisible(NULL)
}

#' Read a CSV from data/ as UTF-8 text columns
#'
#' @param name File name inside data/.
#' @return A data frame with all columns as character.
read_table <- function(name) {
  utils::read.csv(
    file.path("data", name),
    colClasses = "character",
    encoding = "UTF-8",
    fileEncoding = "UTF-8",
    check.names = FALSE
  )
}

#' Check that a table has the expected columns
#'
#' @param df Data frame.
#' @param name File name, for the message.
#' @param cols Required column names.
#' @return `TRUE` when all columns are present.
has_columns <- function(df, name, cols) {
  missing <- setdiff(cols, names(df))
  check(length(missing) == 0,
        paste0(name, ": missing columns ", paste(missing, collapse = ", ")))
  length(missing) == 0
}

#' Is a value filled in (not empty or only spaces)?
#'
#' @param x Character vector.
#' @return Logical vector.
filled <- function(x) !is.na(x) & nzchar(trimws(x))

#' Are coordinates numeric and inside a bounding box?
#'
#' @param x,y Character vectors with coordinates.
#' @param bbox Named numeric vector with xmin, ymin, xmax, ymax.
#' @return Logical vector.
in_bbox <- function(x, y, bbox) {
  x <- suppressWarnings(as.numeric(x))
  y <- suppressWarnings(as.numeric(y))
  !is.na(x) & !is.na(y) &
    x >= bbox[["xmin"]] & x <= bbox[["xmax"]] &
    y >= bbox[["ymin"]] & y <= bbox[["ymax"]]
}

# Stops ---------------------------------------------------------------------

stops <- read_table("stopplaatsen.csv")
stop_cols <- c("id", "route", "volgorde", "via", "naam", "categorie",
               "verhaal", "x_rd", "y_rd", "positie", "bron")

if (has_columns(stops, "stopplaatsen.csv", stop_cols)) {
  ids <- stops$id
  check(!duplicated(ids), "stopplaatsen.csv: duplicate id", ids)
  check(grepl("^[ELVH][0-9]{2}$", ids),
        "stopplaatsen.csv: id is not a route letter plus two digits", ids)
  check(stops$route %in% route_codes,
        "stopplaatsen.csv: unknown route (use E, L, V or H)", ids)
  check(substr(ids, 1, 1) == stops$route,
        "stopplaatsen.csv: id does not start with its route letter", ids)
  check(grepl("^[0-9]+$", stops$volgorde),
        "stopplaatsen.csv: volgorde is not a whole number", ids)
  check(stops$via %in% c("ja", "nee"),
        "stopplaatsen.csv: via must be 'ja' or 'nee'", ids)
  for (col in c("naam", "categorie", "verhaal", "positie", "bron")) {
    check(filled(stops[[col]]),
          paste0("stopplaatsen.csv: empty ", col), ids)
  }
  check(in_bbox(stops$x_rd, stops$y_rd, bbox_rd),
        "stopplaatsen.csv: RD coordinates missing or outside the map area",
        ids)
  for (r in setdiff(route_codes, "E")) {
    check(sum(stops$route == r & stops$via == "ja") >= 2,
          paste0("stopplaatsen.csv: route ", r,
                 " needs at least two stops with via = ja"))
  }
}

# Other hand-made tables ----------------------------------------------------

rwzi <- read_table("rwzi_namen.csv")
if (has_columns(rwzi, "rwzi_namen.csv",
                c("x_rd", "y_rd", "naam", "eem_systeem"))) {
  check(in_bbox(rwzi$x_rd, rwzi$y_rd, bbox_rd),
        "rwzi_namen.csv: RD coordinates missing or outside the map area",
        rwzi$naam)
  check(rwzi$eem_systeem %in% c("ja", "nee"),
        "rwzi_namen.csv: eem_systeem must be 'ja' or 'nee'", rwzi$naam)
}

if (file.exists(file.path("data", "routepunten.csv"))) {
  steer <- read_table("routepunten.csv")
  if (has_columns(steer, "routepunten.csv",
                  c("route", "volgorde", "x_rd", "y_rd", "toelichting"))) {
    check(steer$route %in% route_codes,
          "routepunten.csv: unknown route", steer$route)
    check(!is.na(suppressWarnings(as.numeric(steer$volgorde))),
          "routepunten.csv: volgorde is not a number", steer$route)
    check(in_bbox(steer$x_rd, steer$y_rd, bbox_rd),
          "routepunten.csv: RD coordinates missing or outside the map area",
          steer$route)
  }
}

water <- read_table("water_en_mensen.csv")
if (has_columns(water, "water_en_mensen.csv",
                c("naam", "soort", "x_rd", "y_rd", "bron"))) {
  check(in_bbox(water$x_rd, water$y_rd, bbox_rd),
        "water_en_mensen.csv: RD coordinates missing or outside the map area",
        water$naam)
  check(filled(water$bron), "water_en_mensen.csv: empty bron", water$naam)
}

dagen <- read_table("dagindeling.csv")
if (has_columns(dagen, "dagindeling.csv", c("route", "naam", "dag", "van", "tot"))) {
  stop_ids <- read_table("stopplaatsen.csv")$id
  start_ids <- character()
  if (file.exists(file.path("data", "startpunten.csv"))) {
    starts <- read_table("startpunten.csv")
    if (has_columns(starts, "startpunten.csv", c("id", "route", "naam", "x_rd", "y_rd"))) {
      start_ids <- starts$id
      check(!duplicated(starts$id) & !starts$id %in% stop_ids,
            "startpunten.csv: id not unique or also a stop id", starts$id)
      check(starts$route %in% route_codes, "startpunten.csv: unknown route", starts$route)
      check(in_bbox(as.numeric(starts$x_rd), as.numeric(starts$y_rd), bbox_rd),
            "startpunten.csv: RD coordinates missing or outside the map area", starts$id)
    }
  }
  check(dagen$route %in% route_codes, "dagindeling.csv: unknown route", dagen$route)
  check(dagen$van %in% c(stop_ids, start_ids) & dagen$tot %in% stop_ids,
        "dagindeling.csv: unknown stop", paste(dagen$van, dagen$tot))
  if ("stops" %in% names(dagen)) {
    day_stops <- unlist(strsplit(dagen$stops[filled(dagen$stops)], ";", fixed = TRUE))
    check(day_stops %in% stop_ids, "dagindeling.csv: unknown stop in column stops", day_stops)
  }
}

landschap <- read_table("landschapsnamen.csv")
if (has_columns(landschap, "landschapsnamen.csv", c("naam", "lat", "lon"))) {
  check(in_bbox(landschap$lon, landschap$lat, bbox_wgs84),
        "landschapsnamen.csv: lat/lon missing or outside the map area",
        landschap$naam)
}

routes <- read_table("route_beschrijving.csv")
if (has_columns(routes, "route_beschrijving.csv",
                c("route", "naam", "sterk", "minder"))) {
  check(routes$route %in% route_codes,
        "route_beschrijving.csv: unknown route", routes$route)
}

bronnen <- read_table("bronnen.csv")
if (has_columns(bronnen, "bronnen.csv", c("id", "titel", "stops"))) {
  check(!duplicated(bronnen$id), "bronnen.csv: duplicate id", bronnen$id)
  check(filled(bronnen$titel), "bronnen.csv: empty titel", bronnen$id)
  bron_stops <- unlist(strsplit(bronnen$stops[filled(bronnen$stops)], ";"))
  check(bron_stops %in% stops$id,
        "bronnen.csv: stop id in 'stops' does not exist", bron_stops)
}

# Web map data matches the tables -------------------------------------------

web_file <- file.path("web", "data.json")
check(file.exists(web_file), "web/data.json is missing")

if (file.exists(web_file) && "id" %in% names(stops)) {
  web <- jsonlite::fromJSON(web_file, simplifyVector = FALSE)
  web_ids <- vapply(web$stops$features,
                    function(f) as.character(f$properties$id), character(1))
  only_csv <- setdiff(stops$id, web_ids)
  only_web <- setdiff(web_ids, stops$id)
  check(length(only_csv) == 0,
        paste0("web/data.json is out of date: stops in the csv but not on ",
               "the map: ", paste(only_csv, collapse = ", "),
               ". Run steps 03 to 07 again."))
  check(length(only_web) == 0,
        paste0("web/data.json is out of date: stops on the map but not in ",
               "the csv: ", paste(only_web, collapse = ", "),
               ". Run steps 03 to 07 again."))
}

for (f in c("top10.json", "rem_kaart.json", "rem_kaart.webp", "index.html")) {
  check(file.exists(file.path("web", f)), paste0("web/", f, " is missing"))
}

# Result --------------------------------------------------------------------

if (length(problems) > 0) {
  message("Data check failed (", length(problems), " problem(s)):")
  message(paste0("- ", problems, collapse = "\n"))
  quit(status = 1)
}
message("Data check passed: ", nrow(stops), " stops, all tables consistent.")
