# Unit tests for the REM helpers in R/rem.R (no network needed).

source(testthat::test_path("..", "..", "R", "rem.R"))

test_that("signed_stretch keeps the sign and compresses large values", {
  expect_equal(signed_stretch(c(-4, 0, 4), 0.5), c(-2, 0, 2))
  expect_equal(signed_stretch(1, 0.5), 1)
})

test_that("rem_palette puts the river level on white", {
  cols <- rem_palette(range = c(-4, 4), gamma = 1, style = "boven-onder", n = 100)
  expect_length(cols, 100)
  # symmetric range: the colours on either side of the middle are near white
  expect_true(all(grDevices::col2rgb(cols[50:51]) > 230))
  expect_false(identical(cols[1], rem_palette(c(-4, 4), 1, "blauw", 100)[1]))
})

test_that("the onder-boven style is blue below and brown above the river level", {
  cols <- grDevices::col2rgb(rem_palette(c(-4, 4), 1, "onder-boven", 100))
  expect_gt(cols["blue", 10], cols["red", 10])
  expect_gt(cols["red", 90], cols["blue", 90])
  expect_true(all(cols[, 50:51] > 230))
})

test_that("idw_surface reproduces a constant level and stays within the data range", {
  template <- terra::rast(terra::ext(0, 1000, 0, 1000), resolution = 10, crs = "EPSG:28992")
  pts <- sf::st_as_sf(data.frame(x = c(100, 900, 500), y = c(100, 100, 900), z = -0.4),
                      coords = c("x", "y"), crs = 28992)
  flat <- idw_surface(pts, template, k = 3, coarse_res = 50)
  expect_equal(unname(unlist(terra::global(flat, range, na.rm = TRUE))), c(-0.4, -0.4), tolerance = 1e-6)

  pts$z <- c(0, 1, 2)
  sloped <- idw_surface(pts, template, k = 3, coarse_res = 50)
  rng <- unname(unlist(terra::global(sloped, range, na.rm = TRUE)))
  expect_gte(rng[1], 0)
  expect_lte(rng[2], 2)
})

test_that("relative_elevation subtracts the river level", {
  dtm <- terra::rast(nrows = 2, ncols = 2, vals = c(1, 2, 3, 4))
  lvl <- terra::rast(nrows = 2, ncols = 2, vals = 1)
  expect_equal(as.vector(terra::values(relative_elevation(dtm, lvl))), c(0, 1, 2, 3))
})

test_that("river_level_points takes a low quantile of the bank heights", {
  dtm <- terra::rast(terra::ext(0, 200, 0, 200), resolution = 2, crs = "EPSG:28992")
  terra::values(dtm) <- 1
  river <- sf::st_sf(geometry = sf::st_sfc(sf::st_polygon(list(rbind(
    c(90, 0), c(110, 0), c(110, 200), c(90, 200), c(90, 0)
  ))), crs = 28992))
  dtm[terra::cells(dtm, terra::vect(river))[, 2]] <- NA # water is a gap in AHN
  pts <- river_level_points(dtm, river, spacing = 50, bank_width = 10)
  expect_gt(nrow(pts), 4)
  expect_true(all(abs(pts$z - 1) < 1e-9))
})

test_that("fill_gaps fills small holes", {
  r <- terra::rast(nrows = 10, ncols = 10, vals = 1)
  r[45] <- NA
  expect_false(anyNA(terra::values(fill_gaps(r, 1))))
})

test_that("rem_rgba gives an RGBA array with transparent gaps", {
  r <- terra::rast(nrows = 3, ncols = 4, vals = c(NA, -4, 0, 6, 1, 2, 3, 4, 5, 6, 0, 0))
  a <- rem_rgba(r, range = c(-4, 6))
  expect_equal(dim(a), c(3, 4, 4))
  expect_equal(a[1, 1, 4], 0) # NA cell is transparent
  expect_equal(a[1, 2, 4], 1)
  expect_true(all(a >= 0 & a <= 1))
  # river level (0) is white without hillshade
  expect_true(all(a[1, 3, 1:3] > 0.95))
})

test_that("rem_legend places the ticks on the stretched scale", {
  lg <- rem_legend(range = c(-4, 6), gamma = 0.5)
  expect_match(lg$gradient, "^linear-gradient\\(90deg,")
  expect_equal(lg$ticks$pct[lg$ticks$label == "-4"], 0)
  expect_equal(lg$ticks$pct[lg$ticks$label == "+6"], 100)
  zero <- lg$ticks$pct[lg$ticks$label == "0"]
  expect_equal(zero, round(2 / (2 + sqrt(6)) * 100, 1))
})

test_that("river_level_points also samples along brook lines", {
  dtm <- terra::rast(terra::ext(0, 200, 0, 200), resolution = 2, crs = "EPSG:28992")
  terra::values(dtm) <- rep(seq(2, 0, length.out = 100), each = 100) # sloping north to south
  brook <- sf::st_sf(geometry = sf::st_sfc(sf::st_linestring(rbind(c(100, 10), c(100, 190))), crs = 28992))
  pts <- river_level_points(dtm, brook, spacing = 20, bank_width = 6, prob = 0.05)
  expect_gt(nrow(pts), 5)
  y <- sf::st_coordinates(pts)[, 2]
  expect_gt(stats::cor(y, pts$z), 0.99) # level follows the slope
})

test_that("the fast focal-minimum variant agrees on a flat bank", {
  dtm <- terra::rast(terra::ext(0, 200, 0, 200), resolution = 2, crs = "EPSG:28992")
  terra::values(dtm) <- 1
  brook <- sf::st_sf(geometry = sf::st_sfc(sf::st_linestring(rbind(c(100, 10), c(100, 190))), crs = 28992))
  pts <- river_level_points(dtm, brook, spacing = 20, bank_width = 6, fast = TRUE)
  expect_true(all(abs(pts$z - 1) < 1e-9))
})

test_that("idw_surface has no jumps where the nearest points change", {
  template <- terra::rast(terra::ext(0, 2000, 0, 200), resolution = 10, crs = "EPSG:28992")
  pts <- sf::st_as_sf(data.frame(x = seq(0, 2000, 100), y = 100, z = rep(c(0, 2), length.out = 21)),
                      coords = c("x", "y"), crs = 28992)
  s <- idw_surface(pts, template, k = 4, coarse_res = 10)
  row <- terra::values(s)[terra::cellFromRowCol(s, 1, 1:terra::ncol(s))]
  expect_lt(max(abs(diff(row))), 0.5) # smooth along the row
})

test_that("local_relief is zero on a plane", {
  r <- terra::rast(terra::ext(0, 2000, 0, 2000), resolution = 10, crs = "EPSG:28992")
  terra::values(r) <- rep(seq(0, 5, length.out = 200), times = 200)
  lr <- local_relief(r, radius = 200, coarse = 5)
  inner <- terra::crop(lr, terra::ext(500, 1500, 500, 1500))
  expect_lt(max(abs(unlist(terra::global(inner, range, na.rm = TRUE)))), 0.05)
})

test_that("thin_points keeps one point per cell with the median height", {
  pts <- sf::st_as_sf(data.frame(x = c(1, 2, 3, 150), y = c(1, 1, 1, 1), z = c(0, 1, 5, 2)),
                      coords = c("x", "y"), crs = 28992)
  th <- thin_points(pts, 100)
  expect_equal(nrow(th), 2)
  expect_setequal(th$z, c(1, 2))
})

test_that("rem_palette style ahn runs from blue to red-brown like the AHN layer", {
  cols <- grDevices::col2rgb(rem_palette(range = c(-4, 6), gamma = 0.5, style = "ahn", n = 100))
  expect_gt(cols["blue", 1], cols["red", 1])
  expect_gt(cols["red", 100], cols["blue", 100])
})
