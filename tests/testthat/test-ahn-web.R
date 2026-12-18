# Unit tests for the AHN colours of the web map in R/ahn_web.R (no network needed).

source(testthat::test_path("..", "..", "R", "ahn_web.R"))

test_that("ahn_colours hits the break points and clamps outside the ramp", {
  ramp <- ahn_ramp()
  rgb <- grDevices::col2rgb(ramp$colour) / 255
  got <- ahn_colours(ramp$z)
  expect_equal(unname(got), unname(t(rgb)), tolerance = 1e-9)
  expect_equal(ahn_colours(-50), ahn_colours(min(ramp$z)))
  expect_equal(ahn_colours(500), ahn_colours(max(ramp$z)))
})

test_that("ahn_colours keeps NA and runs from blue (low) to red-brown (high)", {
  got <- ahn_colours(c(NA, -2, 60))
  expect_true(all(is.na(got[1, ])))
  expect_gt(got[2, "b"], got[2, "r"])
  expect_gt(got[3, "r"], got[3, "b"])
})

test_that("ahn_legend gives one gradient stop per break and ticks on the breaks", {
  lg <- ahn_legend()
  expect_match(lg$gradient, "^linear-gradient\\(90deg,")
  expect_equal(lengths(regmatches(lg$gradient, gregexpr("#", lg$gradient))), nrow(ahn_ramp()))
  expect_equal(lg$ticks$label, c("-4", "0", "+4", "+12", "+32", "+80"))
  expect_true(all(diff(lg$ticks$pct) > 0))
})

test_that("fill_small_gaps closes a one-cell hole but not a large one", {
  r <- terra::rast(nrows = 20, ncols = 20, xmin = 0, xmax = 20, ymin = 0, ymax = 20, vals = 1)
  r[5, 5] <- NA
  r[10:19, 10:19] <- NA
  f <- fill_small_gaps(r, passes = 2)
  expect_false(is.na(f[5, 5][[1]]))
  expect_true(is.na(f[15, 15][[1]]))
})
