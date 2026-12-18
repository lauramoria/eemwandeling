# Unit tests for the water level helpers in R/peil.R (no network needed).

source(testthat::test_path("..", "..", "R", "peil.R"))

square <- function(x0, y0, size) {
  sf::st_polygon(list(rbind(c(x0, y0), c(x0 + size, y0), c(x0 + size, y0 + size), c(x0, y0 + size), c(x0, y0))))
}

areas <- function() {
  sf::st_sf(
    code = c("GPG_2", "GPG_1", "GPG_3", "GPG_4"),
    naam = c("Stuw B", "Stuw A", NA, "klein"),
    kunstwerk = c("KST-2", "KST-1", "2078", NA),
    max_peil = c(4.1, 999, NA, 1),
    min_peil = c(3.8, 2.3, NA, 1),
    geometry = sf::st_sfc(
      square(155000, 460000, 500), square(156000, 460000, 500),
      square(157000, 460000, 500), square(158000, 460000, 10),
      crs = 28992
    )
  )
}

test_that("peil_clean drops placeholders and implausible values", {
  expect_equal(peil_clean(c(1.25, 999, -999, NA, 80, -0.4, "2")), c(1.25, NA, NA, NA, NA, -0.4, 2))
})

test_that("peil_seasons reads max as summer and min as winter, and fills a missing one", {
  s <- peil_seasons(c(4.1, 999, NA, 1), c(3.8, 2.3, NA, 1))
  expect_equal(s$zomerpeil, c(4.1, 2.3, NA, 1))
  expect_equal(s$winterpeil, c(3.8, 2.3, NA, 1))
  expect_equal(s$vast, c(FALSE, TRUE, FALSE, TRUE))
})

test_that("peil_class puts a bound in the lower class and keeps NA", {
  expect_equal(peil_class(c(-0.5, 0, 0.01, 1, 15, 15.1, 40, NA)), c(1L, 1L, 2L, 2L, 7L, 8L, 8L, NA))
  expect_equal(nrow(peil_classes), length(unique(peil_classes$colour)))
})

test_that("peil_prepare adds levels and colours, drops slivers and sorts by code", {
  x <- peil_prepare(areas())
  expect_equal(x$code, c("GPG_1", "GPG_2", "GPG_3"))
  expect_equal(x$zomerpeil, c(2.3, 4.1, NA))
  expect_equal(x$winterpeil, c(2.3, 3.8, NA))
  expect_equal(x$kunstwerk, c("KST-1", "KST-2", NA))
  expect_equal(x$kleur, c(peil_classes$colour[3], peil_classes$colour[4], "#9e9e9e"))
})

test_that("peil_prepare keeps only the areas that touch `within`", {
  within <- sf::st_sfc(square(155900, 459900, 300), crs = 28992)
  expect_equal(peil_prepare(areas(), within)$code, "GPG_1")
})

test_that("peil_legend lists the classes in use and the unknown class", {
  lg <- peil_legend(peil_prepare(areas()))
  expect_equal(vapply(lg, `[[`, "", "label"), c("1 tot 2,5", "2,5 tot 5", "streefpeil onbekend"))
})

test_that("peil_write_web writes a FeatureCollection in WGS84 with the legend", {
  path <- tempfile(fileext = ".json")
  peil_write_web(peil_prepare(areas()), path, "test")
  j <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  expect_equal(j$bron, "test")
  expect_true(j$met_peil)
  expect_length(j$data$features, 3)
  f <- j$data$features[[3]]
  expect_equal(f$geometry$type, "MultiPolygon")
  expect_null(f$properties$zomerpeil)
  expect_null(f$properties$klasse)
  lon <- f$geometry$coordinates[[1]][[1]][[1]][[1]]
  lat <- f$geometry$coordinates[[1]][[1]][[1]][[2]]
  expect_true(lon > 5 && lon < 6 && lat > 51.9 && lat < 52.2)
})
