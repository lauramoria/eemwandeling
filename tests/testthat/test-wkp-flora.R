# Unit tests for the water plant helpers in R/wkp_flora.R (no network needed).

source(testthat::test_path("..", "..", "R", "wkp.R"))
source(testthat::test_path("..", "..", "R", "wkp_flora.R"))

conversion <- data.frame(
  Abundatieklasse = c("1", "2", "3", "1", "2", "3"),
  Hoedanigheid.code = c("NVT", "NVT", "NVT", "TansleyS", "TansleyS", "TansleyS"),
  Numeriekewaarde_vanaf = c("0", "5", "50", "1", "4", "8"),
  Numeriekewaarde_tm = c("4.9999", "49.9999", "100", "3", "7", "9"),
  stringsAsFactors = FALSE
)
scores <- data.frame(
  Maatlatgroep = "Natuurlijke watertypen - rivieren", Categorie = as.character(1:5),
  `Abundantieklasse 1` = c("9", "5", "2", "0", "0"), `Abundantieklasse 2` = c("6", "4", "1", "0", "-4"),
  `Abundantieklasse 3` = c("3", "1", "0", "-3", "-9"), check.names = FALSE, stringsAsFactors = FALSE
)

test_that("flora_abundance converts percent and Tansley to classes", {
  expect_equal(flora_abundance(c(2, 5, 50, 3, 7, 9), c("NVT", "NVT", "NVT", "TansleyS", "TansleyS", "TansleyS"),
                               conversion), c(1L, 2L, 3L, 1L, 2L, 3L))
  expect_true(is.na(flora_abundance(5, "BraunBS", conversion)))
})

test_that("flora_species keeps the species level", {
  expect_equal(flora_species(c("Callitriche obtusangula", "Rorippa nasturtium-aquaticum s.l.", "Salix alba subsp. vitellina")),
               c("Callitriche obtusangula", "Rorippa nasturtium-aquaticum s.l.", "Salix alba"))
})

test_that("flora_category uses the genus when the species is not listed", {
  lists <- list(R = data.frame(Biotaxon = c("Chara", "Berula erecta"), R5 = c("1", "2"), stringsAsFactors = FALSE))
  expect_equal(flora_category(c("Chara virgata", "Berula erecta", "Urtica dioica"), NA, "R5", lists),
               c(1L, 2L, NA))
})

test_that("flora_category picks helophytes for emergent plants in M types", {
  lists <- list(helofyten = data.frame(Biotaxon = "Typha", M3 = "4", stringsAsFactors = FALSE),
                hydrofyten = data.frame(Biotaxon = "Typha", M3 = "2", stringsAsFactors = FALSE))
  expect_equal(flora_category(c("Typha latifolia", "Typha latifolia"), c("emers", "ondergedoken"), "M3", lists),
               c(4L, 2L))
})

test_that("flora_score and flora_class follow the tables", {
  s <- flora_score(c(1, 5, 3, NA), c(1, 3, 1, 2), "Natuurlijke watertypen - rivieren", scores)
  expect_equal(s, c(9, -9, 2, NA))
  expect_equal(flora_class(c(s, 1)), c("gewenst", "ongewenst", "gewenst", "niet op de soortenlijst", "minder gewenst"))
})

test_that("flora_growth_form takes the largest share and groups the forms", {
  ebeo <- data.frame(Taxonnaam = c("Nuphar lutea", "Nuphar lutea", "Lemna minor"), Taxontype = "Macrofyten",
                     Kenmerk = "Groeivorm", Categorie = c("Drijfblad", "Submers", "Kroos"),
                     Waarde = c("60", "40", "100"), stringsAsFactors = FALSE)
  g <- flora_growth_form(ebeo)
  expect_equal(g$groeivorm[g$taxon == "Nuphar lutea"], "drijvend")
  expect_equal(g$groeivorm[g$taxon == "Lemna minor"], "drijvend")
})

test_that("flora_genus_form uses the most common form of the species of a genus", {
  growth <- data.frame(taxon = c("Callitriche platycarpa", "Callitriche obtusangula", "Callitriche hamulata", "Alisma"),
                       groeivorm = c("drijvend", "ondergedoken", "ondergedoken", "emers"), stringsAsFactors = FALSE)
  expect_equal(flora_genus_form(c("Callitriche", "Alisma plantago-aquatica", "Urtica dioica"), growth),
               c("ondergedoken", "emers", NA))
})
