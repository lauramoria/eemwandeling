# Unit tests for the check points of stretches not in the BGT (R/bgt.R).

skip_if_not_installed("sf")
suppressPackageStartupMessages(library(sf))
source(testthat::test_path("..", "..", "R", "bgt.R"), local = TRUE)

#' Route segments along the x axis, from and to in km
make_segments <- function(km_van, km_tot, soort, route = "L") {
  lines <- Map(\(a, b) st_linestring(rbind(c(a * 1000, 0), c(b * 1000, 0))), km_van, km_tot)
  st_sf(
    route = route, profiel = "water", soort = soort, km_van = km_van, km_tot = km_tot,
    geometry = st_sfc(unname(lines), crs = 28992)
  )
}

test_that("nearby stretches are merged and short ones left out", {
  x <- make_segments(
    c(0, 0.1, 0.12, 1, 2), c(0.1, 0.12, 0.3, 1.05, 2.1),
    c("geen BGT-weg", "weg", "geen BGT-weg", "geen BGT-weg", "geen BGT-weg")
  )
  out <- bgt_gap_points(x)
  expect_equal(out$km, c(0, 2))
  expect_match(out$omschrijving[1], "km 0 tot 0,3 (300 m)", fixed = TRUE)
  expect_equal(st_coordinates(out)[, "X"], c(210, 2050), ignore_attr = TRUE)
})

test_that("stretches of different routes are not merged; none gives NULL", {
  x <- rbind(make_segments(0, 0.1, "geen BGT-weg"), make_segments(0.1, 0.2, "geen BGT-weg", "V"))
  expect_equal(bgt_gap_points(x)$route, c("L", "V"))
  expect_null(bgt_gap_points(make_segments(0, 1, "weg")))
  expect_null(bgt_gap_points(NULL))
})
