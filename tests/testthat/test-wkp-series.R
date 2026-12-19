# Unit tests for the time series helpers in R/wkp_series.R (no network needed).

source(testthat::test_path("..", "..", "R", "wkp.R"))
source(testthat::test_path("..", "..", "R", "wkp_series.R"))

mw <- function(...) {
  x <- data.frame(..., stringsAsFactors = FALSE)
  if (is.null(x$Begindatum)) x$Begindatum <- x$Monsterophaaldatum
  if (is.null(x$Limietsymbool)) x$Limietsymbool <- NA_character_
  if (is.null(x$KwaliteitsoordeelCode)) x$KwaliteitsoordeelCode <- "00"
  x
}

test_that("wkp_series_select keeps the layer's parameters and forms, depth in cm", {
  x <- mw(
    MeetobjectCode = "P1",
    Monsterophaaldatum = "2024-05-01",
    GrootheidCode = c("ZICHT", "DIEPTE", "CONCTTE", "CONCTTE", "CONCTTE", "BEDKG", "CONCTTE", "GELDHD"),
    ParameterCode = c(NA, NA, "Fe", "Ptot", "Cl", "KROOS", "Ptot", NA),
    HoedanigheidCode = c("NVT", "NVT", "nf", "P", "NVT", "NVT", "Pnf", "20oC"),
    EenheidCode = c("dm", "dm", "mg/l", "mg/l", "mg/l", "%", "mg/l", "mS/m"),
    Numeriekewaarde = c("4", "12", "1.5", "0.2", "40", "30", "0.1", "55")
  )
  out <- wkp_series_select(x)
  expect_equal(out$key, c("ZICHT", "DIEPTE", "Fe", "Ptot", "Cl", "KROOS", "EGV"))
  expect_equal(out$waarde[1:2], c(40, 120))
  expect_equal(out$eenheid[1], "cm")
})

test_that("missing values (quality code 99) are dropped", {
  x <- mw(MeetobjectCode = "P1", Monsterophaaldatum = "2024-05-01", GrootheidCode = "ZICHT",
          ParameterCode = NA, HoedanigheidCode = "NVT", EenheidCode = "dm",
          Numeriekewaarde = c("999999999999", "7"), KwaliteitsoordeelCode = c("99", "00"))
  expect_equal(wkp_series_select(x)$waarde, 70)
})

test_that("values below the limit keep the limit and are halved in waarde_calc", {
  x <- mw(MeetobjectCode = "P1", Monsterophaaldatum = "2024-05-01", GrootheidCode = "CONCTTE",
          ParameterCode = "NH4", HoedanigheidCode = "N", EenheidCode = "mg/l",
          Numeriekewaarde = "0.05", Limietsymbool = "<")
  out <- wkp_series_select(x)
  expect_equal(out$waarde, 0.05)
  expect_equal(out$waarde_calc, 0.025)
})

test_that("wkp_series_one_form keeps the form with the most values per point", {
  v <- data.frame(meetobject = "P1", datum = as.Date("2024-01-01") + 0:3, key = "Fe",
                  hoedanigheid = c("nf", "nf", "nf", "NVT"), eenheid = "mg/l", limiet = "",
                  waarde = 1, waarde_calc = 1, stringsAsFactors = FALSE)
  expect_equal(unique(wkp_series_one_form(v)$hoedanigheid), "nf")
})

test_that("wkp_np_ratio divides N by P per sample and skips values below the limit", {
  v <- data.frame(meetobject = "P1",
                  datum = as.Date(c("2024-01-01", "2024-01-01", "2024-02-01", "2024-02-01", "2024-03-01")),
                  key = c("Ntot", "Ptot", "Ntot", "Ptot", "Ntot"), hoedanigheid = c("N", "P", "N", "P", "N"),
                  eenheid = "mg/l", limiet = c("", "", "", "<", ""),
                  waarde = c(3, 0.2, 2, 0.05, 1), stringsAsFactors = FALSE)
  v$waarde_calc <- v$waarde
  np <- wkp_np_ratio(v)
  expect_equal(nrow(np), 1)
  expect_equal(np$waarde, 15)
  expect_equal(np$key, "NP")
})

test_that("wkp_series_inventory lists missing parameters with n = 0", {
  v <- data.frame(meetobject = "P1", key = "Ptot", stringsAsFactors = FALSE)
  inv <- wkp_series_inventory(v, c("P1", "P2"))
  expect_equal(nrow(inv), 2 * nrow(wkp_series_parameters))
  expect_equal(inv$n[inv$meetobject == "P1" & inv$key == "Ptot"], 1L)
  expect_true(all(inv$n[inv$meetobject == "P2"] == 0))
})

test_that("wkp_series_json gives one series per measured parameter", {
  pts <- data.frame(meetobject = "P1", omschrijving = "Beek", lon = 5.4, lat = 52.1,
                    beheerder = "W", bron = "WKP", stringsAsFactors = FALSE)
  v <- data.frame(meetobject = "P1", datum = as.Date(c("2020-01-01", "2021-01-01")), key = "Fe",
                  hoedanigheid = "nf", eenheid = "mg/l", limiet = c("<", ""), waarde = c(0.1, 2),
                  waarde_calc = c(0.05, 2), stringsAsFactors = FALSE)
  js <- wkp_series_json(pts, v, list(periode = "2019\u20132025", opgehaald = "x", bron = "y"))
  expect_equal(names(js$punten[[1]]$r), "Fe")
  expect_equal(js$punten[[1]]$r$Fe$o, I(0L))
  expect_equal(js$punten[[1]]$periode, "2020\u20132021")
  txt <- jsonlite::toJSON(js, auto_unbox = TRUE)
  expect_match(txt, '"o":\\[0\\]')
})

test_that("values that are not plausible are left out", {
  raw <- data.frame(
    MeetobjectCode = rep("P1", 4),
    Monsterophaaldatum = rep("2024-05-01", 4),
    GrootheidCode = c("CONCTTE", "CONCTTE", "pH", "pH"),
    ParameterCode = c("NH4", "NH4", NA, NA),
    HoedanigheidCode = c("N", "N", "NVT", "NVT"),
    EenheidCode = c("mg/l", "mg/l", "-", "-"),
    Limietsymbool = NA, KwaliteitsoordeelCode = "00",
    Numeriekewaarde = c("0.4", "128", "7.4", "2.1"),
    Begindatum = rep("2024-05-01", 4),
    stringsAsFactors = FALSE
  )
  out <- wkp_series_select(raw)
  expect_equal(sort(out$waarde), c(0.4, 7.4))
})

test_that("the top percentile of sulphate is left out", {
  v <- data.frame(meetobject = "P1", datum = Sys.Date(), key = "SO4",
                  hoedanigheid = "NVT", eenheid = "mg/l", limiet = "",
                  waarde = c(1:100, 5000), waarde_calc = c(1:100, 5000),
                  stringsAsFactors = FALSE)
  out <- wkp_series_cut_top(v, c(SO4 = 0.99))
  expect_false(5000 %in% out$waarde)
  expect_equal(nrow(out), 100)
  expect_true(attr(out, "grens")[["SO4"]] < 5000)
  # a parameter that is not listed keeps everything
  expect_equal(nrow(wkp_series_cut_top(v, c(Cl = 0.99))), nrow(v))
})
