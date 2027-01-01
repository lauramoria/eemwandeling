# Export for the field and for reading: GPX, a GeoPackage for QField and a
# Word document, all built from the web map data (web/data.json) and the
# tables in data/. Runs in GitHub Actions on every merge to main; the files
# are attached to the release "veld-nieuwste".
#
# Run from the repository root:
#   Rscript scripts/export_veld_en_word.R [output folder]
#
# Needs R packages sf and jsonlite, and pandoc on the PATH for the Word file.
# Routes in web/data.json are simplified to about 4 m, which is fine for
# navigation.

suppressPackageStartupMessages({
  library(sf)
  library(jsonlite)
})

args <- commandArgs(trailingOnly = TRUE)
out_dir <- if (length(args) > 0) args[[1]] else "release"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

web <- jsonlite::fromJSON(file.path("web", "data.json"), simplifyVector = FALSE)

route_names <- c(
  L = "Lunterse Beek (start Lunteren)",
  V = "Valkse Beek (start Wekerom)",
  H = "Woudenbergse Grift en Heiligenbergerbeek (start Veenendaal)"
)
profile_names <- c(water = "dicht bij het water",
                   onverhard = "zo veel mogelijk onverhard")

#' Convert a GeoJSON feature collection from web/data.json to sf
#'
#' @param fc A feature collection as a nested list.
#' @return An sf data frame in WGS84 (EPSG:4326).
fc_to_sf <- function(fc) {
  if (length(fc$features) == 0) {
    return(NULL)
  }
  sf::st_read(jsonlite::toJSON(fc, auto_unbox = TRUE, digits = NA,
                               null = "null"),
              quiet = TRUE)
}

#' Replace NULL by NA so list columns can become data frame columns
#'
#' @param x A value.
#' @return `x`, or `NA` when it is `NULL`.
null_na <- function(x) if (is.null(x)) NA else x

#' Escape text for XML (GPX)
#'
#' @param x Character vector.
#' @return Escaped character vector.
xml_esc <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  gsub("\"", "&quot;", x, fixed = TRUE)
}

routes <- fc_to_sf(web$routes)
stops <- fc_to_sf(web$stops)
checks <- fc_to_sf(web$controle)
# add the stretches that are not in the BGT, with an explanation for in the field
source(file.path("R", "bgt.R"))
source(file.path("R", "fieldchecks.R"))
gaps <- bgt_gap_points(fc_to_sf(web$route_bgt))
if (!is.null(checks)) checks$uitleg <- ""
if (!is.null(gaps)) {
  gaps$uitleg <- bgt_gap_note()
  for (col in setdiff(names(checks), names(gaps))) gaps[[col]] <- NA
  checks <- if (is.null(checks)) gaps else rbind(checks, gaps[, names(checks)])
}
if (!is.null(checks)) checks <- checks[order(checks$profiel, checks$route, checks$km), ]
water_people <- fc_to_sf(web$watermensen)
rwzi <- fc_to_sf(web$rwzi)
stop_km <- do.call(rbind, lapply(web$stopkm, function(r) {
  data.frame(id = r$id, route = r$route, profiel = r$profiel,
             km = as.numeric(r$km_langs_route))
}))
comparison <- do.call(rbind, lapply(web$vergelijking, function(r) {
  as.data.frame(lapply(r, null_na), check.names = FALSE)
}))
descriptions <- utils::read.csv(file.path("data", "route_beschrijving.csv"),
                                encoding = "UTF-8", colClasses = "character")
sources <- utils::read.csv(file.path("data", "bronnen.csv"),
                           encoding = "UTF-8", colClasses = "character")

# GPX: one file per route and profile, with the track and the stops --------

#' Write one GPX file with a track and waypoints
#'
#' @param path Output file.
#' @param name Track name.
#' @param line sf geometry (LINESTRING or MULTILINESTRING) in WGS84.
#' @param points sf data frame of waypoints with columns `wpt_name`, `wpt_desc`.
#' @return The path, invisibly.
write_gpx <- function(path, name, line, points) {
  parts <- sf::st_cast(sf::st_geometry(line), "LINESTRING")
  segs <- vapply(parts, function(p) {
    xy <- sf::st_coordinates(p)
    paste0("<trkseg>",
           paste0("<trkpt lat=\"", sprintf("%.6f", xy[, "Y"]), "\" lon=\"",
                  sprintf("%.6f", xy[, "X"]), "\"/>", collapse = ""),
           "</trkseg>")
  }, character(1))
  wpts <- if (!is.null(points) && nrow(points) > 0) {
    xy <- sf::st_coordinates(points)
    paste0("<wpt lat=\"", sprintf("%.6f", xy[, "Y"]), "\" lon=\"",
           sprintf("%.6f", xy[, "X"]), "\"><name>", xml_esc(points$wpt_name),
           "</name><desc>", xml_esc(points$wpt_desc), "</desc></wpt>",
           collapse = "\n")
  } else {
    ""
  }
  writeLines(c(
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
    "<gpx version=\"1.1\" creator=\"Eemwandeling\" xmlns=\"http://www.topografix.com/GPX/1/1\">",
    wpts,
    paste0("<trk><name>", xml_esc(name), "</name>", paste(segs, collapse = ""),
           "</trk>"),
    "</gpx>"
  ), path, useBytes = TRUE)
  invisible(path)
}

#' Waypoints of a route: the stops and the points to check in the field
#'
#' @param r,p Route code and profile.
#' @param from Distance along the route where the walk starts (km); points
#'   before it are left out and the distances count from there.
#' @return sf data frame with columns `wpt_name` and `wpt_desc`.
route_waypoints <- function(r, p, from = 0) {
  km <- stop_km[stop_km$route == r & stop_km$profiel == p & stop_km$km >= from - 0.05, ]
  km <- km[order(km$km), ]
  km$km <- pmax(round(km$km - from, 1), 0)
  pts <- stops[match(km$id, stops$id), ]
  pts$wpt_name <- paste(km$id, pts$naam)
  pts$wpt_desc <- paste0("km ", format(km$km, decimal.mark = ",", trim = TRUE), ". ",
                         pts$verhaal)
  pts <- pts[, c("wpt_name", "wpt_desc")]
  ck <- checks[checks$route == r & checks$profiel == p & checks$km >= from, ]
  if (!is.null(ck) && nrow(ck) > 0) {
    ck$wpt_name <- paste0("Controleren km ", format(round(ck$km - from, 2), decimal.mark = ",", trim = TRUE))
    ck$wpt_desc <- trimws(paste(ck$omschrijving, ck$uitleg))
    pts <- rbind(pts, ck[, c("wpt_name", "wpt_desc")])
  }
  pts
}

#' The part of a route from a point on it to its end
#'
#' The lines in web/data.json are simplified, so distances along them differ a
#' little from the real ones. The cut is therefore at the place on the line
#' nearest to the point, within 1 km of the expected distance.
#'
#' @param line sf geometry (one LINESTRING) in WGS84.
#' @param lon,lat Point to start from.
#' @param share Expected place of the point, as a share of the line length.
#' @return sfc LINESTRING in WGS84.
line_from_point <- function(line, lon, lat, share) {
  xy <- sf::st_coordinates(sf::st_transform(sf::st_geometry(line), 28992))[, 1:2]
  pt <- sf::st_coordinates(sf::st_transform(sf::st_sfc(sf::st_point(c(lon, lat)), crs = 4326), 28992))[1, 1:2]
  n <- nrow(xy)
  a <- xy[-n, , drop = FALSE]
  d <- xy[-1, , drop = FALSE] - a
  len <- sqrt(rowSums(d^2))
  t <- ((pt[1] - a[, 1]) * d[, 1] + (pt[2] - a[, 2]) * d[, 2]) / pmax(len^2, 1e-9)
  t <- pmin(pmax(t, 0), 1)
  foot <- a + d * t
  away <- sqrt((foot[, 1] - pt[1])^2 + (foot[, 2] - pt[2])^2)
  along <- cumsum(c(0, len))[-n] + t * len
  away[abs(along - share * sum(len)) > 1000] <- Inf
  i <- which.min(away)
  cut <- rbind(foot[i, ], xy[(i + 1):n, , drop = FALSE])
  sf::st_transform(sf::st_sfc(sf::st_linestring(unname(cut)), crs = 28992), 4326)
}

gpx_files <- character()
for (i in seq_len(nrow(routes))) {
  r <- routes$route[i]
  p <- routes$profiel[i]
  title <- paste0("Eemwandeling ", route_names[[r]], ", ", profile_names[[p]])
  f <- file.path(out_dir, paste0("Eemwandeling_route_", r, "_", p, ".gpx"))
  write_gpx(f, title, routes[i, ], route_waypoints(r, p))
  gpx_files <- c(gpx_files, f)
}

# the three-day routes: from their own start, with the start and the end of
# each day as waypoints
day_plan <- do.call(rbind, lapply(web$dagen, as.data.frame))
for (i in seq_len(nrow(routes))) {
  r <- routes$route[i]
  p <- routes$profiel[i]
  d <- day_plan[day_plan$route == r & day_plan$profiel == p, ]
  if (nrow(d) == 0) next
  d <- d[order(d$dag), ]
  from <- d$km_van[1]
  line <- if (from > 0) {
    line_from_point(routes[i, ], d$van_lon[1], d$van_lat[1], from / routes$km[i])
  } else {
    sf::st_geometry(routes[i, ])
  }
  nl_km <- function(x) format(round(x, 1), decimal.mark = ",", trim = TRUE)
  ends <- sf::st_as_sf(
    data.frame(
      wpt_name = c(paste("Start:", sub("^Start: ", "", d$van_naam[1])), paste0("Einde dag ", d$dag, ": ", d$tot_naam)),
      wpt_desc = c(
        paste0("km 0. In drie dagen: ", nl_km(max(d$km_tot) - from), " km."),
        paste0("km ", nl_km(d$km_tot - from), ". Dag ", d$dag, ": ", nl_km(d$km), " km.")
      ),
      lon = c(d$van_lon[1], d$tot_lon), lat = c(d$van_lat[1], d$tot_lat)
    ),
    coords = c("lon", "lat"), crs = 4326
  )
  pts <- route_waypoints(r, p, from)
  ends <- sf::st_set_geometry(ends, attr(pts, "sf_column"))
  f <- file.path(out_dir, paste0("Eemwandeling_drie_dagen_", r, "_", p, ".gpx"))
  write_gpx(f, paste0("Eemwandeling in drie dagen vanaf ", d$naam[1], ", ", profile_names[[p]]),
            line, rbind(ends, pts))
  gpx_files <- c(gpx_files, f)
}

# GeoPackage for QField -----------------------------------------------------

gpkg <- file.path(out_dir, "Eemwandeling_veld.gpkg")
if (file.exists(gpkg)) file.remove(gpkg)
to_rd <- function(x) sf::st_transform(x, 28992)
sf::st_write(to_rd(routes), gpkg, layer = "routes", quiet = TRUE)
sf::st_write(to_rd(stops), gpkg, layer = "stopplaatsen", quiet = TRUE)
if (!is.null(checks)) {
  # form to fill in: tap a point, choose a verdict; import_veldcontroles.R reads it back
  sf::st_write(check_point_form(to_rd(checks)), gpkg, layer = "te_controleren", quiet = TRUE)
}
if (!is.null(water_people)) {
  sf::st_write(to_rd(water_people), gpkg, layer = "water_en_mensen",
               quiet = TRUE)
}
if (!is.null(rwzi)) sf::st_write(to_rd(rwzi), gpkg, layer = "rwzi", quiet = TRUE)
# earlier field checks (public summary: verdict, date, place; no remarks or photos)
status_csv <- file.path("data", "veldcontroles_status.csv")
if (file.exists(status_csv)) {
  earlier <- utils::read.csv(status_csv, encoding = "UTF-8", stringsAsFactors = FALSE)
  if (nrow(earlier) > 0) {
    earlier <- sf::st_as_sf(earlier, coords = c("x_rd", "y_rd"), crs = 28992)
    sf::st_write(earlier, gpkg, layer = "eerdere_controles", quiet = TRUE)
  }
}
sf::st_write(sources, gpkg, layer = "bronnen", quiet = TRUE)

# own points, for places without a check point: a separate, empty file, so that
# it can be copied back to the laptop after the walk (see README)
field_gpkg <- file.path(out_dir, "Eemwandeling_veldcontroles.gpkg")
if (file.exists(field_gpkg)) file.remove(field_gpkg)
sf::st_write(empty_field_checks(28992), field_gpkg, layer = "veldcontroles", quiet = TRUE)

readme <- file.path(out_dir, "LEESMIJ_QField.txt")
writeLines(c(
  "Eemwandeling: bestanden voor onderweg",
  "",
  "QField (Android/iOS): pak de zip uit op de telefoon en open Eemwandeling.qgs (of Eemwandeling_veld.gpkg).",
  "Laag 'Te controleren': tik op een roze driehoek, tik op het potlood en kies een oordeel",
  "(prima om te lopen, alternatieve route zoeken, niet begaanbaar, ...), opmerking en foto.",
  "Laag 'Eigen punt toevoegen': alleen voor plekken zonder driehoek.",
  "Terug naar de laptop: deel de hele projectmap (zip) vanuit QField naar",
  "Google Drive, map DrinkbareEem/veld/terug. Draai op de laptop Rscript scripts/import_veldcontroles.R,",
  "daarna de pipeline, en commit data/veldcontroles_status.csv en web/ (opmerkingen en foto's blijven lokaal).",
  "",
  "Wandelapp (OsmAnd, Organic Maps, ...): open een van de GPX-bestanden. Elk bestand bevat de route",
  "en de stops, plus punten om in het veld te controleren.",
  "",
  "Routes zijn berekend en niet verkend: toegankelijkheid, afsluitingen en oversteken in het veld controleren.",
  "Bronnen: TOP10NL (Kadaster, CC BY 4.0), BGT en AHN (CC0) via PDOK; paden (c) OpenStreetMap-bijdragers (ODbL).",
  paste0("Gemaakt op ", format(Sys.Date(), "%d-%m-%Y"), " uit https://github.com/lauramoria/eemwandeling")
), readme, useBytes = TRUE)

zip_file <- file.path(out_dir, "Eemwandeling_QField.zip")
if (file.exists(zip_file)) file.remove(zip_file)
utils::zip(zip_file, c(gpkg, field_gpkg, gpx_files, readme), flags = "-j -q",
           zip = unname(Sys.which("zip")))

# Word document -------------------------------------------------------------

nl <- function(x) format(x, decimal.mark = ",", trim = TRUE)
md <- c(
  "---",
  "title: \"Eemwandeling: drie routeopties van beek naar Eemmeer\"",
  paste0("date: \"", format(Sys.Date(), "%d-%m-%Y"), "\""),
  "lang: nl",
  "---",
  "",
  "Werkversie. Alle routes en stops zijn een voorstel. De stops zijn niet bezocht. De routes zijn berekend en nog niet verkend: toegankelijkheid, afsluitingen en oversteken moeten in het veld gecontroleerd worden. Klompenpaden komen uit OpenStreetMap; de officiële route kan afwijken of tijdelijk verlegd zijn (broedseizoen).",
  "",
  "Interactieve kaart: <https://lauramoria.github.io/eemwandeling/>",
  ""
)
for (r in names(route_names)) {
  d <- descriptions[descriptions$route == r, ]
  md <- c(md, paste0("# ", route_names[[r]]), "",
          paste0("**Waarom deze route.** ", d$sterk), "",
          paste0("**Waarom niet.** ", d$minder), "")
  cmp <- comparison[comparison$route == r, ]
  md <- c(md,
          "| Profiel | Deel | km | voetpad | fietspad | onverhard | weg |",
          "|---|---|---:|---:|---:|---:|---:|",
          paste0("| ", profile_names[cmp$profiel], " | ", cmp$deel, " | ",
                 nl(cmp$km), " | ", nl(cmp$km_voetpad), " | ",
                 nl(cmp$km_fietspad), " | ", nl(cmp$km_onverhard), " | ",
                 nl(cmp$km_weg), " |"),
          "", "Afstanden in km.", "")
  km <- stop_km[stop_km$route == r & stop_km$profiel == "water", ]
  km <- km[order(km$km), ]
  md <- c(md, "## Stopplaatsen (profiel dicht bij het water)", "")
  for (j in seq_len(nrow(km))) {
    s <- stops[stops$id == km$id[j], ]
    bron <- trimws(strsplit(s$bron, ";")[[1]])
    md <- c(md,
            paste0("### ", s$id, " ", s$naam, " (km ", nl(km$km[j]), ")"), "",
            s$verhaal, "",
            if (!is.na(s$goed) && nzchar(s$goed)) c(paste0("*Wat helpt het water hier:* ", s$goed), "") else NULL,
            if (!is.na(s$speelt) && nzchar(s$speelt)) c(paste0("*Wat speelt hier:* ", s$speelt), "") else NULL,
            paste0("*Locatie bepaald:* ", s$positie), "",
            "*Bron:*", "",
            paste0("- ", bron), "")
  }
}
days <- do.call(rbind, lapply(web$dagen, as.data.frame))
days <- days[days$profiel == "onverhard", ]
md <- c(md, "# In drie dagen, ongeveer 40 km", "",
        "Per route een voorstel voor drie dagen met twee stops per dag (uitgaande van ongeveer 3,5 km per uur en 45 tot 60 minuten per stop; profiel zo veel mogelijk onverhard, zonder zijsprongen). Overnachten, eten en openbaar vervoer zijn nog niet uitgezocht.", "")
for (r in unique(days$route)) {
  x <- days[days$route == r, ]
  st <- if (is.null(x$stops_namen)) rep("", nrow(x)) else x$stops_namen
  md <- c(md, paste0("## Vanaf ", x$naam[1], ": ", nl(round(max(x$km_tot) - min(x$km_van), 1)), " km"), "",
          paste0("- Dag ", x$dag, ": ", x$van_naam, " tot ", x$tot_naam, ", ", nl(x$km), " km",
                 ifelse(nzchar(st), paste0(" (stops: ", st, ")"), "")), "")
}
md <- c(md, "# Bronnen", "")
for (o in unique(sources$onderwerp)) {
  b <- sources[sources$onderwerp == o, ]
  md <- c(md, paste0("## ", toupper(substr(o, 1, 1)), substring(o, 2)), "")
  md <- c(md, paste0(
    "- **", b$titel, "**. ", b$uitgever,
    ifelse(nzchar(b$jaar), paste0(", ", b$jaar), ""),
    ifelse(nzchar(b$url), paste0(". <", b$url, ">"), ""),
    ifelse(nzchar(b$stops), paste0(". Stops: ", gsub(";", ", ", b$stops)), ""),
    ifelse(nzchar(b$wat_gebruikt), paste0(". Gebruikt: ", b$wat_gebruikt), ""),
    ifelse(nzchar(b$bewerking), paste0(" Bewerking: ", b$bewerking), "")
  ), "")
}
md <- c(md, "", "Kaartdata: TOP10NL (Kadaster, CC BY 4.0), BGT en AHN (CC0) via PDOK; paden en wandelroutes © OpenStreetMap-bijdragers (ODbL). Werkwijze en gebruik van AI: docs/BRONNEN.md in de repository.")

md_file <- file.path(out_dir, "Eemwandeling_routeopties.md")
writeLines(md, md_file, useBytes = TRUE)
docx <- file.path(out_dir, "Eemwandeling_routeopties.docx")
status <- system2("pandoc", c(shQuote(md_file), "-o", shQuote(docx)))
if (status != 0) stop("pandoc failed")

message("Written to ", out_dir, ": ", length(gpx_files), " GPX, ",
        basename(gpkg), ", ", basename(zip_file), ", ", basename(docx))
