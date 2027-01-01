source("../../R/wkp.R")
source("../../R/mspaf.R")

test_that("only full, measured SSDs with enough taxa are used", {
  expect_true(all(mspaf_quality_ok(c(1111, 1211, 1122, 1222))))
  expect_false(mspaf_quality_ok(1311)) # more than two taxa only
  expect_false(mspaf_quality_ok(1336)) # read-across
  expect_false(mspaf_quality_ok(2411)) # no slope
  expect_true(is.na(mspaf_quality_ok(NA)) || !mspaf_quality_ok(NA))
})

test_that("PAF follows the log-normal SSD", {
  # at the midpoint half the species are above their effect level
  expect_equal(mspaf_paf(100, 2, 0.7), 0.5)
  expect_equal(mspaf_paf(10^(2 + 0.7), 2, 0.7), stats::pnorm(1))
  expect_true(is.na(mspaf_paf(0, 2, 0.7)))
  # mu and sigma are recycled over several concentrations
  expect_equal(mspaf_paf(c(100, 100), 2, 0.7), c(0.5, 0.5))
})

ssd <- data.frame(
  cas = c("1-1-1", "2-2-2", "3-3-3"),
  stof = c("stof a", "stof b", "metaal"),
  moa = c("groep x", "groep x", "Iron"),
  mu_ec50 = c(2, 2, 3), sigma_ec50 = c(0.7, 0.7, 1), ok_ec50 = TRUE,
  mu_noec = c(1, 1, 2), sigma_noec = c(0.7, 0.7, 1), ok_noec = TRUE,
  stringsAsFactors = FALSE
)
vals <- data.frame(
  meetobject = "P1", datum = as.Date("2024-05-01"),
  cas = c("1-1-1", "2-2-2", "3-3-3"),
  parameter = c("a", "b", "Fe"), stofnaam = c("stof a", "stof b", "ijzer"),
  hoedanigheid = "NVT", limiet = "", waarde = c(50, 50, 1000),
  stringsAsFactors = FALSE
)

test_that("concentrations in one mode of action are added", {
  out <- mspaf_mixture(vals[1:2, ], ssd, "ec50")
  # two times 50 ug/l of substances with midpoint 100 ug/l is one hazard unit
  expect_equal(nrow(out), 1)
  expect_equal(out$mspaf, 0.5)
  expect_equal(out$n_stoffen, 2L)
})

test_that("modes of action are combined as independent actions", {
  out <- mspaf_mixture(vals, ssd, "ec50")
  metaal <- mspaf_paf(1000, 3, 1)
  expect_equal(out$mspaf, 1 - (1 - 0.5) * (1 - metaal))
  # the natural substance can be left out
  zonder <- mspaf_mixture(vals, ssd, "ec50", exclude = "3-3-3")
  expect_equal(zonder$mspaf, 0.5)
})

test_that("values below the detection limit are left out", {
  v <- vals
  v$limiet[1:2] <- "<"
  out <- mspaf_mixture(v, ssd, "ec50")
  expect_equal(out$n_stoffen, 1L)
  expect_equal(out$stof_top, "ijzer")
})

test_that("the five classes follow the SFTox boundaries", {
  expect_equal(mspaf_class(0.004, 0), 1L)
  expect_equal(mspaf_class(0.02, 0), 2L)
  expect_equal(mspaf_class(0.2, 0.004), 3L)
  expect_equal(mspaf_class(0.6, 0.05), 4L)
  expect_equal(mspaf_class(0.9, 0.2), 5L)
  expect_equal(mspaf_class(c(0, 0.9), c(0, 0.2)), c(1L, 5L))
})

test_that("values are read from the WKP layout and converted to ug/l", {
  raw <- data.frame(
    MeetobjectCode = rep("P1", 4),
    Monsterophaaldatum = rep("2024-05-01", 4),
    GrootheidCode = c("CONCTTE", "CONCTTE", "CONCTTE", "T"),
    ParameterCASnummer = c("1-1-1", "2-2-2", "3-3-3", "4-4-4"),
    ParameterCode = c("a", "b", "c", "T"),
    ParameterOmschrijving = c("stof a", "stof b", "stof c", "temperatuur"),
    EenheidCode = c("mg/l", "ug/l", "ug/l", "oC"),
    HoedanigheidCode = c("NVT", "nf", "NVT", "NVT"),
    Limietsymbool = c(NA, "<", NA, NA),
    Numeriekewaarde = c("0.5", "0.01", "1", "15"),
    KwaliteitsoordeelCode = c("00", "00", "99", "00"),
    stringsAsFactors = FALSE
  )
  out <- mspaf_values_select(raw)
  expect_equal(nrow(out), 2) # the missing value and the temperature are dropped
  expect_equal(out$waarde[out$cas == "1-1-1"], 500)
  expect_equal(out$limiet[out$cas == "2-2-2"], "<")
})

test_that("a substance is used once per sample, filtered first", {
  v <- rbind(vals[1, ], vals[1, ])
  v$hoedanigheid <- c("NVT", "nf")
  v$waarde <- c(10, 20)
  out <- mspaf_one_form(v)
  expect_equal(nrow(out), 1)
  expect_equal(out$waarde, 20)
  expect_equal(out$hoedanigheid, "nf")
})

test_that("mspaf_ssd_table lists every measured substance with its SSD", {
  values <- data.frame(
    meetobject = c("A", "A", "B", "B"),
    datum = as.Date("2024-05-01"),
    cas = c("1", "1", "2", "3"),
    stofnaam = c("stof een", "stof een", "stof twee", "stof drie"),
    limiet = c("", "<", "", ""),
    waarde = c(1, 0.1, 2, 3),
    stringsAsFactors = FALSE)
  ssd <- data.frame(
    cas = c("1", "2"), stof = c("one", "two"), moa = c("narcosis", "AChE"),
    mu_noec = c(1, 2), sigma_noec = c(.7, .7), q_noec = c("1111", "3111"),
    ok_noec = c(TRUE, FALSE),
    mu_ec50 = c(2, 3), sigma_ec50 = c(.7, .7), q_ec50 = c("1211", "3111"),
    ok_ec50 = c(TRUE, FALSE), stringsAsFactors = FALSE)
  groepen <- data.frame(cas = c("1", "2"), groep = c("PAK", "geneesmiddel"),
                        stringsAsFactors = FALSE)
  out <- mspaf_ssd_table(values, ssd, groepen)
  expect_equal(nrow(out), 3)
  expect_equal(sum(out$meegeteld), 1)
  r1 <- out[out$cas == "1", ]
  expect_equal(r1$n_metingen, 2)
  expect_equal(r1$n_boven_meetgrens, 1)
  expect_equal(r1$groep, "PAK")
  expect_equal(r1$q_noec, "1111")
  # a substance without an SSD is listed, but does not count
  r3 <- out[out$cas == "3", ]
  expect_false(r3$ssd_bekend)
  expect_false(r3$meegeteld)
  # a substance with a weak SSD is listed as known but not counted
  r2 <- out[out$cas == "2", ]
  expect_true(r2$ssd_bekend)
  expect_false(r2$meegeteld)
})
