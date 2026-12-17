# Unit tests for the WKP helpers in R/wkp.R (no network needed).

source(testthat::test_path("..", "..", "R", "wkp.R"))

mw <- function(...) {
  x <- data.frame(..., stringsAsFactors = FALSE)
  if (is.null(x$GrootheidCode)) x$GrootheidCode <- "CONCTTE"
  x
}

test_that("krw_class follows the class bounds, bound itself included", {
  upper <- c(0.11, 0.22, 0.33)
  expect_equal(krw_class(c(0.05, 0.11, 0.12, 0.22, 0.3, 0.5, NA), upper),
               c("goed", "goed", "matig", "matig", "ontoereikend", "slecht", NA))
  expect_true(all(is.na(krw_class(c(1, 2), c(1, NA, 3)))))
})

test_that("wkp_select keeps the walk's parameters and halves values below the limit", {
  x <- mw(
    MeetobjectCode = "P1", Monsterophaaldatum = c("2024-05-01", "2024-05-01", "2024-06-01", NA),
    Begindatum = "2024-07-01",
    ParameterCode = c("Ptot", "Cl", "imdcpd", "Ntot"), HoedanigheidCode = c("P", "NVT", "NVT", "N"),
    EenheidCode = c("mg/l", "mg/l", "ug/l", "mg/l"), Limietsymbool = c(NA, NA, "<", NA),
    Numeriekewaarde = c("0.2", "40", "0.005", "2.5"), KwaliteitsoordeelCode = "00"
  )
  out <- wkp_select(x)
  expect_equal(out$parameter, c("Ptot", "imdcpd", "Ntot"))
  expect_equal(out$waarde_calc, c(0.2, 0.0025, 2.5))
  expect_equal(out$datum[3], as.Date("2024-07-01"))
})

test_that("wkp_select keeps one E. coli value per sample", {
  x <- mw(
    MeetobjectCode = "P1", Monsterophaaldatum = "2024-05-01", Begindatum = "2024-05-01",
    ParameterCode = "E_COLI", HoedanigheidCode = "KVE", EenheidCode = "n/dl",
    GrootheidCode = c("AANTPVLME", "CONCTTE"), Limietsymbool = NA,
    Numeriekewaarde = "591", KwaliteitsoordeelCode = "00"
  )
  expect_equal(nrow(wkp_select(x)), 1)
})

test_that("wkp_summarise uses April to September for the summer mean", {
  v <- data.frame(meetobject = "P1",
                  datum = as.Date(c("2024-01-15", "2024-04-15", "2024-09-15", "2024-10-15")),
                  parameter = "Ptot", hoedanigheid = "P", eenheid = "mg/l",
                  limiet = c("", "", "<", ""), waarde = c(1, 0.2, 0.1, 3),
                  waarde_calc = c(1, 0.2, 0.05, 3))
  s <- wkp_summarise(v)
  expect_equal(s$n, 4)
  expect_equal(s$n_zomer, 2)
  expect_equal(s$zomergemiddelde, 0.125)
  expect_equal(s$jaargemiddelde, mean(c(1, 0.2, 0.05, 3)))
  expect_equal(s$maximum, 3)
  expect_equal(s$n_onder_detectiegrens, 1)
})

test_that("wkp_assess uses the goal of the water body and the reference values", {
  doelen <- data.frame(
    WaterlichaamCode = "WL1", WaterlichaamNaam = "Beek", WaterlichaamKRWwatertypeCode = "R5",
    KRWdoelensetOmschrijving = "set 2025", KRWkwaliteitselementCode = "Ptot",
    Classificatie = c("goed", "matig", "ontoereikend", "slecht"),
    BovengrensWaarde = c("0.11", "0.22", "0.33", NA), stringsAsFactors = FALSE
  )
  s <- data.frame(meetobject = c("P1", "P2", "P1", "P1"), waterlichaam = c("WL1", NA, "WL1", "WL1"),
                  parameter = c("Ptot", "Ptot", "imdcpd", "NO3"), hoedanigheid = c("P", "P", "NVT", "N"),
                  zomergemiddelde = c(0.25, 0.25, NA, NA), jaargemiddelde = c(0.3, 0.3, 0.01, 5),
                  maximum = c(0.5, 0.5, 0.02, 12), stringsAsFactors = FALSE)
  a <- wkp_assess(s, doelen)
  expect_equal(a$klasse, c("ontoereikend", NA, "voldoet niet", "voldoet niet"))
  expect_equal(a$norm_goed, c(0.11, NA, 0.0083, 11.3))
  expect_match(a$norm_bron[1], "Beek")
})

test_that("wkp_link_stops prefers a stream point with enough years", {
  stops <- data.frame(id = "S1", x_rd = 0, y_rd = 0)
  mo <- data.frame(meetobject = c("ditch", "brook_short", "brook"),
                   x = c(10, 20, 300), y = 0, krw_watertype = c("M3", "R5", "R5"),
                   jaren_nutrienten = c(7, 1, 5))
  out <- wkp_link_stops(stops, mo, max_dist = 1000, min_years = 2)
  expect_equal(out$meetobject, c("ditch", "brook_short", "brook"))
  expect_equal(out$meetobject[out$hoofdmeetpunt], "brook")
  expect_null(wkp_link_stops(stops, mo, max_dist = 5))
})
