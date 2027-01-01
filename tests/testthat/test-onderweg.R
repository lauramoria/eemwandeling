# Unit tests for the walkers' page in R/onderweg.R (no network needed).

source(testthat::test_path("..", "..", "R", "onderweg.R"))

test_that("tiles_around gives the known tile and its neighbours", {
  # Koppelpoort, Amersfoort: reference from the slippy map formula with sec()
  lat <- 52.1611 * pi / 180
  y <- floor((1 - log(tan(lat) + 1 / cos(lat)) / pi) / 2 * 2^14)
  x <- floor((5.38121 + 180) / 360 * 2^14)
  expect_equal(tiles_around(5.38121, 52.1611, 14, margin = 0L), paste(14, x, y, sep = "/"))
  around <- tiles_around(c(5.38121, 5.38122), c(52.1611, 52.1611), 14)
  expect_length(around, 9)
  expect_true(paste(14, x + 1, y - 1, sep = "/") %in% around)
})

test_that("geojson_points flattens nested coordinates", {
  polygon <- list(list(list(list(5.1, 52.1), list(5.2, 52.2))))
  expect_equal(unname(geojson_points(polygon)), rbind(c(5.1, 52.1), c(5.2, 52.2)))
})

test_that("onderweg_data keeps one profile per route and turns lon/lat around", {
  data <- jsonlite::fromJSON(testthat::test_path("..", "..", "web", "data.json"), simplifyVector = FALSE)
  out <- onderweg_data(data)
  expect_setequal(vapply(out$routes, `[[`, "", "route"), c("L", "V", "H"))
  expect_gt(out$routes[[1]]$punten[[1]][1], 51)
  expect_length(out$stops, length(data$stops$features))
  expect_lt(length(out$tegels), 1000)
  expect_error(onderweg_data(data, brook = "Onbekend"), "not found")
})
