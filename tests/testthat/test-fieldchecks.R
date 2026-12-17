# Unit tests for the field checks (R/fieldchecks.R); no network needed.

for (pkg in c("sf", "dplyr", "purrr", "readr")) {
  skip_if_not_installed(pkg)
}
suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(purrr)
  library(readr)
})
eem_root <- testthat::test_path("..", "..")
source(file.path(eem_root, "R", "config.R"), local = TRUE)
source(file.path(eem_root, "R", "fieldchecks.R"), local = TRUE)

#' Field checks at points (x, y) with verdicts and dates
make_checks <- function(x, y, oordeel, datum, uuid = paste0("u", seq_along(x))) {
  st_sf(
    uuid = uuid, oordeel = oordeel, opmerking = "tekst", foto = NA_character_,
    datum = as.POSIXct(datum, tz = "UTC"), route = "L", profiel = "water", km = 1,
    controlepunt = NA_character_,
    geometry = st_sfc(map2(x, y, \(a, b) st_point(c(a, b))), crs = 28992)
  )
}

test_that("the R verdicts match the QGIS form", {
  py <- readLines(file.path(eem_root, "qgis", "veldcontroles_form.py"), encoding = "UTF-8")
  for (choice in field_check_choices()) {
    expect_true(any(grepl(choice, py, fixed = TRUE)), info = choice)
  }
  expect_true(all(field_check_avoid() %in% field_check_choices()))
})

test_that("the latest verdict at a place wins", {
  ck <- make_checks(c(0, 10, 500), c(0, 0, 0),
    c("niet begaanbaar", "prima om te lopen", "niet begaanbaar"),
    c("2027-01-01", "2027-02-01", "2027-01-01"))
  latest <- latest_per_place(ck, 30)
  expect_setequal(latest$uuid, c("u2", "u3"))
})

test_that("avoid_segments marks only the nearest segment of a blocking check", {
  wegen <- st_sf(id = 1:3, geometry = st_sfc(
    st_linestring(rbind(c(0, 0), c(100, 0))),
    st_linestring(rbind(c(0, 50), c(100, 50))),
    st_linestring(rbind(c(0, 1000), c(100, 1000))),
    crs = 28992
  ))
  ck <- make_checks(c(50, 50, 50), c(5, 990, 40), c("niet begaanbaar", "opmerking", "prima om te lopen"),
    c("2027-01-01", "2027-01-01", "2027-01-01"))
  expect_equal(avoid_segments(wegen, ck, 30), 1L)
  far <- make_checks(200, 500, "niet begaanbaar", "2027-01-01")
  expect_length(avoid_segments(wegen, far, 30), 0)
})

test_that("check points judged fine drop off the list, others get the verdict", {
  pts <- st_sf(km = c(1, 2, 3), omschrijving = c("a", "b", "c"), geometry = st_sfc(
    st_point(c(0, 0)), st_point(c(1000, 0)), st_point(c(2000, 0)),
    crs = 28992
  ))
  ck <- make_checks(c(5, 1010), c(0, 0), c("prima om te lopen", "alternatieve route zoeken"),
    c("2027-01-01", "2027-01-02"))
  out <- annotate_check_points(pts, ck, 30)
  expect_equal(out$omschrijving, c("b", "c"))
  expect_equal(out$veldoordeel, c("alternatieve route zoeken", NA))
  expect_equal(out$velddatum, c("2027-01-02", NA))
  none <- annotate_check_points(pts, empty_field_checks(), 30)
  expect_equal(nrow(none), 3)
  expect_true(all(is.na(none$veldoordeel)))
})

test_that("field checks survive in their own folder and the public summary has no remarks", {
  root <- tempfile("eem")
  dir.create(file.path(root, "data"), recursive = TRUE)
  cfg <- eem_config(root)
  path <- ensure_field_checks(cfg)
  expect_true(file.exists(path))
  expect_equal(as.character(st_layers(path)$geomtype[[1]]), "Point")
  # a second call keeps what is there
  st_write(make_checks(1, 1, "niet begaanbaar", "2027-01-01"), path, layer = "veldcontroles", append = TRUE, quiet = TRUE)
  ensure_field_checks(cfg)
  # a copy from a phone with the same check (same uuid) and a new one
  st_write(make_checks(c(1, 300), c(1, 300), c("niet begaanbaar", "opmerking"), c("2027-01-01", "2027-01-03"), c("u1", "u9")),
    file.path(cfg$field_checks_dir, "telefoon.gpkg"), layer = "veldcontroles", quiet = TRUE)
  ck <- read_field_checks(cfg)
  expect_setequal(ck$uuid, c("u1", "u9"))
  write_field_check_status(ck, cfg$field_checks_status)
  csv <- read_csv(cfg$field_checks_status, show_col_types = FALSE)
  expect_false(any(c("opmerking", "foto") %in% names(csv)))
  expect_equal(nrow(csv), 2)
  # the summary alone is read back as well
  unlink(cfg$field_checks_dir, recursive = TRUE)
  expect_setequal(read_field_checks(cfg)$uuid, c("u1", "u9"))
  unlink(root, recursive = TRUE)
})

test_that("checks, notes and ticked check points come back from a QField GeoPackage", {
  skip_if_not_installed("stringr")
  library(stringr)
  root <- tempfile("eem")
  dir.create(file.path(root, "data"), recursive = TRUE)
  cfg <- eem_config(root)
  from <- file.path(tempfile("terug"))
  dir.create(file.path(from, "DCIM"), recursive = TRUE)
  writeBin(as.raw(1:10), file.path(from, "DCIM", "hek.jpg"))
  phone <- file.path(from, "Eemwandeling_veld.gpkg")
  v <- make_checks(10, 10, "niet begaanbaar", "2027-01-05")
  v$foto <- "DCIM/hek.jpg"
  st_write(v, phone, layer = "veldcontroles", quiet = TRUE)
  notes <- st_sf(titel = "Ijsvogel", notitie = "bij de brug", categorie = "verhaal", foto = NA_character_,
    datum = as.POSIXct("2027-01-05 12:00", tz = "UTC"), geometry = st_sfc(st_point(c(500, 500)), crs = 28992))
  st_write(notes, phone, layer = "aantekeningen", quiet = TRUE)
  ticks <- st_sf(profiel = "water", route = "L", km = c(3.2, 4), soort = "kruising", omschrijving = c("x", "y"),
    gecontroleerd = c(TRUE, FALSE), opmerking = c("veilig", NA),
    geometry = st_sfc(st_point(c(900, 0)), st_point(c(950, 0)), crs = 28992))
  st_write(ticks, phone, layer = "te_controleren", quiet = TRUE)

  ck <- suppressMessages(import_field_checks(cfg, from))
  expect_equal(nrow(ck), 3)
  expect_setequal(ck$oordeel, c("niet begaanbaar", "opmerking", "prima om te lopen"))
  expect_equal(ck$opmerking[ck$oordeel == "opmerking"], "Ijsvogel: bij de brug")
  expect_true(file.exists(file.path(cfg$field_checks_dir, "DCIM", "hek.jpg")))
  expect_true(file.exists(file.path(cfg$field_checks_dir, "import_Eemwandeling_veld.gpkg")))
  # importing again replaces instead of adding
  ck2 <- suppressMessages(import_field_checks(cfg, from))
  expect_equal(nrow(ck2), 3)
  csv <- read_csv(cfg$field_checks_status, show_col_types = FALSE)
  expect_equal(nrow(csv), 3)
  expect_false("opmerking" %in% names(csv))
  unlink(c(root, from), recursive = TRUE)
})

test_that("ticked points of the first local field package come back", {
  skip_if_not_installed("stringr")
  library(stringr)
  phone <- tempfile(fileext = ".gpkg")
  x <- st_sf(
    route = "L", profiel = "water", km = 1:4, soort = "kruising", omschrijving = letters[1:4],
    status = c("in orde", "probleem", "nog bekijken", "nog bekijken"), opmerking = c("", "hek dicht", "", "mooi pad"),
    foto = "", geometry = st_sfc(map(1:4, \(i) st_point(c(i * 100, 0))), crs = 28992)
  )
  st_write(x, phone, layer = "veldcontrole", quiet = TRUE)
  out <- field_checks_from_gpkg(phone)
  expect_equal(out$controlepunt, c("a", "b", "d"))
  expect_equal(out$oordeel, c("prima om te lopen", "opmerking", "opmerking"))
  expect_equal(out$opmerking[2:3], c("Probleem: hek dicht", "mooi pad"))
  unlink(phone)
})

test_that("check points become one form per place and come back by id", {
  skip_if_not_installed("stringr")
  library(stringr)
  bgt <- "Pad niet in de BGT, km %s tot %s (100 m): bestaat het pad?"
  pts <- st_sf(
    route = c("L", "V", "L", "L", "L"), profiel = c("water", "water", "onverhard", "water", "water"),
    km = c(10.5, 12, 11, 10.5, 20), soort = c("bgt", "bgt", "bgt", "kruising", "bgt"),
    omschrijving = c(sprintf(bgt, "10,5", "10,6"), sprintf(bgt, "12", "12,1"), sprintf(bgt, "11", "11,1"),
      "Kruising", sprintf(bgt, "20", "20,1")),
    geometry = st_sfc(map(c(0, 5, 10, 0, 500), \(x) st_point(c(x, 0))), crs = 28992)
  )
  form <- check_point_form(pts)
  expect_equal(nrow(form), 3)
  expect_equal(anyDuplicated(form$id), 0L)
  expect_equal(form$ook_op[form$soort == "bgt" & form$km == 10.5], "L (onverhard) km 11; V (water) km 12")
  expect_setequal(form$id, check_point_form(pts[5:1, ])$id)

  phone <- tempfile(fileext = ".gpkg")
  st_write(form, phone, layer = "te_controleren", quiet = TRUE)
  expect_equal(nrow(field_checks_from_gpkg(phone)), 0)
  form$oordeel[1] <- "niet begaanbaar"
  form$datum[1] <- as.POSIXct("2027-01-05 12:00", tz = "UTC")
  form$opmerking[2] <- "mooi"
  st_write(form, phone, layer = "te_controleren", quiet = TRUE, delete_dsn = TRUE)
  out <- field_checks_from_gpkg(phone)
  expect_equal(out$uuid, form$id[1:2])
  expect_equal(out$oordeel, c("niet begaanbaar", "opmerking"))
  expect_equal(format(out$datum[1], "%Y-%m-%d", tz = "UTC"), "2027-01-05")
  expect_false(is.na(out$datum[2]))
  unlink(phone)
})
