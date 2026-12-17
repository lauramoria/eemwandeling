# Checks on the stop table and on the published map (index.html on GitHub Pages).
# These guard against a stop that is changed in data/stopplaatsen.csv but not
# in the map, or a page that was not rebuilt.

root <- testthat::test_path("..", "..")
stops <- utils::read.csv(file.path(root, "data", "stopplaatsen.csv"), encoding = "UTF-8")

test_that("stop table has the expected columns and valid codes", {
  expect_true(all(c("id", "route", "volgorde", "via", "naam", "categorie", "verhaal",
                    "x_rd", "y_rd", "positie", "bron") %in% names(stops)))
  expect_false(any(duplicated(stops$id)))
  expect_true(all(stops$route %in% c("L", "V", "H", "E")))
  expect_true(all(stops$via %in% c("ja", "nee")))
  expect_true(all(substr(stops$id, 1, 1) == stops$route))
  known <- c("beek", "beekherstel", "geschiedenis", "ontmoeten", "verhalen",
             "water_en_wijk", "waterdiertjes", "waterkwaliteit")
  expect_true(all(stops$categorie %in% known), info = paste(setdiff(stops$categorie, known), collapse = ", "))
})

test_that("every stop has a story, a position method and a source", {
  for (col in c("naam", "verhaal", "positie", "bron")) {
    empty <- stops$id[is.na(stops[[col]]) | trimws(stops[[col]]) == ""]
    expect_length(empty, 0)
  }
})

test_that("stops lie in the Gelderse Vallei - Eemmeer area (RD New)", {
  expect_true(all(stops$x_rd > 128000 & stops$x_rd < 198000))
  expect_true(all(stops$y_rd > 430000 & stops$y_rd < 497000))
})

test_that("the order of the through stops (via = ja) is unique per route", {
  via <- stops[stops$via == "ja", ]
  dup <- via$id[duplicated(via[, c("route", "volgorde")])]
  expect_length(dup, 0)
})

test_that("web/data.json has every stop at the same place as the csv", {
  web <- jsonlite::fromJSON(file.path(root, "web", "data.json"), simplifyVector = FALSE)
  ids <- vapply(web$stops$features, function(f) f$properties$id, "")
  expect_setequal(ids, stops$id)
  lonlat <- t(vapply(web$stops$features, function(f) unlist(f$geometry$coordinates), numeric(2)))
  web_pts <- sf::st_transform(sf::st_as_sf(data.frame(id = ids, lonlat), coords = c("X1", "X2"), crs = 4326), 28992)
  csv_pts <- sf::st_as_sf(stops[match(ids, stops$id), ], coords = c("x_rd", "y_rd"), crs = 28992)
  dist <- as.numeric(sf::st_distance(web_pts, csv_pts, by_element = TRUE))
  expect_true(all(dist < 5), info = paste(ids[dist >= 5], collapse = ", "))
})

test_that("the published page (index.html) carries the same stops as web/data.json", {
  html <- readLines(file.path(root, "index.html"), warn = FALSE, encoding = "UTF-8")
  line <- grep("window.EMBED=", html, fixed = TRUE, value = TRUE)
  expect_length(line, 1)
  json <- sub("^.*window\\.EMBED=(.*);</script>.*$", "\\1", line)
  embed <- jsonlite::fromJSON(gsub("<\\/", "</", json, fixed = TRUE), simplifyVector = FALSE)
  web <- jsonlite::fromJSON(file.path(root, "web", "data.json"), simplifyVector = FALSE)
  props <- function(x) lapply(x$stops$features, function(f) f$properties[c("id", "naam", "verhaal", "bron")])
  expect_identical(props(embed$data), props(web))
})
