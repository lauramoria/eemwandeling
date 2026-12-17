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
