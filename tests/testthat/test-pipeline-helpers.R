# Unit tests for the helpers of the R pipeline (no network or downloads needed).
# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tests/testthat")'

for (pkg in c("sf", "dplyr", "purrr", "stringr", "tibble", "tidyr", "readr", "jsonlite", "base64enc")) {
  skip_if_not_installed(pkg)
}
suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(purrr)
  library(stringr)
  library(tibble)
  library(tidyr)
  library(readr)
})
eem_root <- testthat::test_path("..", "..")
for (f in c("config.R", "io.R", "pdok.R", "osm.R", "layers.R", "bgt.R", "elevation.R", "webmap.R", "standalone.R")) {
  source(file.path(eem_root, "R", f), local = TRUE)
}

test_that("the configuration matches the Python settings", {
  cfg <- eem_config(eem_root)
  expect_equal(cfg$crs, 28992)
  expect_equal(cfg$bbox_wgs84, c(5.28, 51.94, 5.78, 52.33))
  expect_named(cfg$profiles, c("water", "onverhard"))
  expect_equal(unname(cfg$profiles$water$factor["onverhard"]), 0.85)
  expect_equal(cfg$eem_systeem[["Groote Valksche Beek"]], "Grote Valkse Beek")
  expect_true(file.exists(file.path(cfg$data, "stopplaatsen.csv")))
})

test_that("bbox_tiles splits column by column like the Python version", {
  t <- bbox_tiles(c(0, 0, 4, 2), n = 2)
  expect_length(t, 4)
  expect_equal(t[[1]], c(0, 0, 2, 1))
  expect_equal(t[[2]], c(0, 1, 2, 2))
  expect_equal(t[[3]], c(2, 0, 4, 1))
})

test_that("prop_text handles strings, arrays and missing values", {
  expect_equal(prop_text(NULL), "")
  expect_equal(prop_text("hoofdweg"), "hoofdweg")
  expect_equal(prop_text(list("lokale weg", "hoofdweg")), "lokale weg|hoofdweg")
})

test_that("OSM tags become TOP10NL road attributes", {
  x <- osm_classify(
    highway = c("cycleway", "path", "path", "track", "track", "residential", "primary", "footway"),
    surface = c(NA, NA, "asphalt", NA, NA, NA, NA, "gravel"),
    tracktype = c(NA, NA, NA, "grade1", "grade3", NA, NA, NA),
    bicycle = c(NA, "designated", NA, NA, NA, NA, NA, NA),
    foot = c(NA, NA, NA, NA, NA, NA, NA, NA)
  )
  expect_equal(x$hoofdverkeersgebruik[1:3], c("fietsers, bromfietsers", "fietsers, bromfietsers", "voetgangers"))
  expect_equal(x$verhardingstype, c("verhard", "onverhard", "verhard", "verhard", "onverhard", "verhard", "verhard", "half verhard"))
  expect_equal(x$typeweg[6:7], c("straat", "regionale weg"))
})

test_that("BGT functions map to kinds of path", {
  expect_equal(
    bgt_kind(
      c("voetpad", "voetpad", "fietspad", "ruiterpad", NA, "rijbaan lokale weg", "rijbaan lokale weg"),
      c("gesloten verharding", "onverhard", "open verharding", NA, NA, "half verhard", "gesloten verharding")
    ),
    c("voetpad", "onverhard pad", "fietspad", "onverhard pad", "geen BGT-weg", "onverharde weg", "weg")
  )
})

test_that("arange behaves like numpy.arange", {
  expect_equal(arange(0, 30, 10), c(0, 10, 20))
  expect_equal(arange(0, 31, 10), c(0, 10, 20, 30))
  expect_length(arange(5, 5, 1), 0)
})

test_that("gaussian_filter keeps a constant field and smooths a spike symmetrically", {
  m <- matrix(3, 20, 20)
  expect_equal(gaussian_filter(m, 1), m)
  s <- matrix(0, 21, 21)
  s[11, 11] <- 1
  g <- gaussian_filter(s, 1)
  expect_equal(sum(g), 1, tolerance = 1e-9)
  expect_equal(g[10, 11], g[12, 11])
  expect_equal(g[11, 10], g[10, 11])
})

test_that("np_gradient uses central differences inside and one-sided at the edges", {
  z <- outer(1:5, 1:4, \(i, j) 2 * i + 3 * j)
  g <- np_gradient(z, 1)
  expect_true(all(abs(g$dy - 2) < 1e-12))
  expect_true(all(abs(g$dx - 3) < 1e-12))
})

test_that("chaikin keeps the end points and doubles the inner segments", {
  m <- rbind(c(0, 0), c(10, 0), c(10, 10))
  out <- chaikin(m, 1)
  expect_equal(out[1, ], c(0, 0))
  expect_equal(out[nrow(out), ], c(10, 10))
  expect_equal(nrow(out), 2 + 2 * 2)
})

test_that("snap_line rounds half up to the grid and drops collapsed lines", {
  expect_equal(snap_line(rbind(c(4, 5), c(15, 26)), 10), rbind(c(0, 10), c(20, 30)))
  expect_null(snap_line(rbind(c(1, 1), c(2, 2)), 10))
})

test_that("geojson_list rounds coordinates and drops missing properties", {
  x <- st_sf(a = c(1.123456789, NA), b = c("x", "y"), geometry = st_sfc(st_point(c(155000, 463000)), st_point(c(156000, 464000)), crs = 28992))
  j <- geojson_list(x, 1, c("a", "b"))
  expect_length(j$features, 2)
  expect_equal(j$features[[1]]$properties$a, 1.12346)
  expect_null(j$features[[2]]$properties$a)
  expect_equal(j$features[[1]]$geometry$type, "Point")
  expect_true(all(abs(unlist(j$features[[1]]$geometry$coordinates) - c(5.39, 52.15)) < 0.1))
})

test_that("standalone_html embeds data, fonts and Leaflet", {
  web <- tempfile("web")
  on.exit(unlink(web, recursive = TRUE), add = TRUE)
  dir.create(file.path(web, "lib", "fonts"), recursive = TRUE)
  writeLines(c(
    "<html><head>",
    '<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.css">',
    '<style>@font-face{src:url(lib/fonts/f.woff2)}</style>',
    '<script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js"></script>',
    "</head><body></body></html>"
  ), file.path(web, "index.html"))
  writeLines(".leaflet{}", file.path(web, "lib", "leaflet.css"))
  writeLines("var L={}; // </script>", file.path(web, "lib", "leaflet.js"))
  writeBin(as.raw(1:4), file.path(web, "lib", "fonts", "f.woff2"))
  writeBin(as.raw(1:4), file.path(web, "rem_kaart.webp"))
  writeLines('{"bounds":[[51.9,5.2],[52.3,5.8]]}', file.path(web, "rem_kaart.json"))
  writeLines('{"routes":[],"t":"a</b"}', file.path(web, "data.json"))
  writeLines('{"paden":[]}', file.path(web, "top10.json"))
  html <- standalone_html(web)
  expect_match(html, "<style>.leaflet{}", fixed = TRUE)
  expect_match(html, "<\\/script>", fixed = TRUE)
  expect_match(html, "url(data:font/woff2;base64,", fixed = TRUE)
  expect_match(html, '<body>\n<script>window.EMBED={"data":{"routes":[],"t":"a<\\/b"}', fixed = TRUE)
  expect_match(html, '"rem":{"bounds":[[51.9,5.2],[52.3,5.8]],"url":"data:image/webp;base64,AQIDBA=="}', fixed = TRUE)
})

test_that("write_gpx writes waypoints and an escaped track name", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "routes.R"), local = TRUE)
  f <- tempfile(fileext = ".gpx")
  on.exit(unlink(f), add = TRUE)
  line <- st_sfc(st_linestring(rbind(c(5.1, 52.1), c(5.2, 52.2))), crs = 4326)
  stops <- st_sf(name = "E01 Koppelpoort", desc = "Water & stad", geometry = st_sfc(st_point(c(5.15, 52.15)), crs = 4326))
  write_gpx(f, "Route <L>", line, stops)
  txt <- read_file(f)
  expect_match(txt, '<wpt lat="52.150000" lon="5.150000"><name>E01 Koppelpoort</name><desc>Water &amp; stad</desc></wpt>', fixed = TRUE)
  expect_match(txt, "<name>Route &lt;L&gt;</name>", fixed = TRUE)
  expect_equal(lengths(regmatches(txt, gregexpr("<trkpt", txt))), 2)
})

test_that("edge_class orders unpaved, foot path, cycle path, road", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "routes.R"), local = TRUE)
  expect_equal(
    edge_class(c("straat", "straat", "lokale weg", "overig"), c("voetgangers", "fietsers, bromfietsers", "gemengd verkeer", "gemengd verkeer"), c("onverhard", "verhard", "verhard", "verhard")),
    c("onverhard", "fietspad", "lokale weg", "overig")
  )
})

test_that("hand-made check points are placed on the route with their km", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "routes.R"), local = TRUE)
  line <- st_sfc(st_linestring(rbind(c(0, 0), c(1000, 0), c(1000, 1000))), crs = 28992)
  extra <- st_sf(route = c("L", "L", "V"), omschrijving = c("a", "b", "c"),
    geometry = st_sfc(st_point(c(300, 40)), st_point(c(1050, 600)), st_point(c(0, 0)), crs = 28992))
  out <- extra_checks(line, extra, "L")
  expect_equal(out$omschrijving, c("a", "b"))
  expect_equal(out$km, c(0.3, 1.6))
  expect_equal(st_coordinates(out$geometry)[, "X"], c(300, 1000))
  expect_equal(unique(out$soort), "pad langs beek")
  expect_equal(nrow(extra_checks(line, NULL, "L")), 0)
  # a route without extra points can still be added to its other check points
  expect_equal(nrow(bind_rows(out, extra_checks(line, extra, "H"))), 2)
})

test_that("route points are placed between the stops by volgorde", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "routes.R"), local = TRUE)
  pt <- st_point(c(0, 0))
  stops <- st_sf(id = c("V02", "V01", "V03", "E01"), route = c("V", "V", "V", "E"), volgorde = c(2, 1, 3, 1),
    via = c("ja", "ja", "nee", "ja"), geometry = st_sfc(pt, pt, pt, pt, crs = 28992))
  steer <- st_sf(route = c("V", "L"), volgorde = c(1.5, 1.5), geometry = st_sfc(pt, pt, crs = 28992))
  expect_equal(via_points(stops, steer, "V")$id, c("V01", NA, "V02", "E01"))
  expect_equal(via_points(stops, NULL, "V")$id, c("V01", "V02", "E01"))
})

test_that("map sheets cover the whole route and follow each other", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "print.R"), local = TRUE)
  line <- st_sfc(st_linestring(rbind(c(0, 0), c(12000, 0), c(12000, 9000))), crs = 28992)
  s <- route_sheets(line, 4850, 6000, margin = 350, overlap = 300)
  expect_equal(s$km_from[1], 0)
  expect_equal(s$km_to[nrow(s)], 21)
  expect_true(all(s$km_from[-1] < s$km_to[-nrow(s)]))
  expect_equal(unique(round(s$xmax - s$xmin)), 4850)
  # every point of the route lies on a sheet, away from its edge
  p <- st_coordinates(st_line_interpolate(rep(line, 211), seq(0, 21000, 100)))
  on <- sapply(seq_len(nrow(p)), \(i) any(p[i, 1] >= s$xmin + 340 & p[i, 1] <= s$xmax - 340 & p[i, 2] >= s$ymin + 340 & p[i, 2] <= s$ymax - 340))
  expect_true(all(on))
  expect_equal(km_points(line, 5)$km, c(5, 10, 15, 20))
})

test_that("labels that overlap are left out", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "print.R"), local = TRUE)
  expect_equal(free_labels(c(0, 5, 20), c(0, 0, 0), c(8, 8, 8), c(2, 2, 2)), c(TRUE, FALSE, TRUE))
  expect_equal(free_labels(0, 0, 8, 2, taken = rbind(c(-1, -1, 1, 1))), FALSE)
  expect_equal(dutch(c(-0.4, 5)), c("\u22120,4", "5"))
  expect_equal(dutch(5, 1), "5,0")
})

test_that("day lengths follow from the stops along the route", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "days.R"), local = TRUE)
  stops <- tibble(
    route = "V", profiel = rep(c("onverhard", "water"), each = 3), id = rep(c("V02", "V03", "E06"), 2),
    naam = rep(c("Begin", "Midden", "Eind"), 2), km_langs_route = c(7, 24.5, 58, 7, 24, 56)
  )
  days <- tibble(route = "V", naam = "Kort", dag = 1:2, van = c("V02", "V03"), tot = c("V03", "E06"))
  d <- day_lengths(days, stops)
  expect_equal(d$km, c(17.5, 33.5, 17, 32))
  expect_equal(d$tot_naam, rep(c("Midden", "Eind"), 2))
  expect_error(day_lengths(mutate(days, van = rev(van), tot = rev(van)), stops), "walking order")
  expect_error(day_lengths(mutate(days, van = "X99"), stops), "walking order")
})

test_that("start points get their distance along each route profile", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "routes.R"), local = TRUE)
  source(file.path(eem_root, "R", "days.R"), local = TRUE)
  routes <- st_sf(
    route = "V", profiel = c("onverhard", "water"),
    geometry = st_sfc(st_linestring(rbind(c(0, 0), c(10000, 0))), st_linestring(rbind(c(0, 0), c(0, 10), c(8000, 10))), crs = 28992)
  )
  starts <- tibble(id = "VS1", route = "V", naam = "Start", x_rd = 3000, y_rd = 50)
  k <- start_km(starts, routes)
  expect_equal(k$profiel, c("onverhard", "water"))
  expect_equal(k$km_langs_route, c(3, 3))
  expect_equal(nrow(start_km(starts[0, ], routes)), 0)
  # routes without a start point are left out
  expect_equal(nrow(start_km(mutate(starts, route = "L"), routes)), 0)
})

test_that("a route can be cut at a distance along it", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "print.R"), local = TRUE)
  line <- st_sfc(st_linestring(rbind(c(0, 0), c(1000, 0), c(1000, 1000))), crs = 28992)
  cut <- line_from(line, 0.5)
  expect_equal(as.numeric(st_length(cut)), 1500)
  expect_equal(unname(st_coordinates(cut)[1, 1:2]), c(500, 0))
  expect_equal(as.numeric(st_length(line_from(line, 1.2))), 800)
})

test_that("the stops of a day are named", {
  skip_if_not_installed("sfnetworks")
  source(file.path(eem_root, "R", "days.R"), local = TRUE)
  s <- tibble(id = c("V03", "V05", "E04"), naam = c("Groot Stoutenburg", "Bloeidaal", "Ocrieteiland"))
  expect_equal(day_stops_text(c("V03;V05", "E04", NA, "V03;V05;E04"), s), c("Groot Stoutenburg en Bloeidaal", "Ocrieteiland", "", "Groot Stoutenburg, Bloeidaal en Ocrieteiland"))
})
