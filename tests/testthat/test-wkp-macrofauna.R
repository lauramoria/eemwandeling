# Unit tests for the macrofauna helpers in R/wkp_macrofauna.R (no network needed).

source(testthat::test_path("..", "..", "R", "wkp_macrofauna.R"))

ebeo <- data.frame(
  Taxonnaam = c("A", "A", "A", "B", "B", "C"),
  Taxontype = "Macrofauna",
  Kenmerk = c("Saprobie", "Saprobie", "Substraat", "Saprobie", "Substraat", "Saprobie"),
  Categorie = c("Oligosaproob", "B-mesosaproob", "Slib", "Polysaproob", "Hout", "Oligosaproob"),
  Waarde = c("6", "4", "1", "10", "1", "0"),
  stringsAsFactors = FALSE
)

test_that("mf_taxon_shares makes the shares of a taxon add up to 1", {
  s <- mf_taxon_shares(ebeo)
  expect_equal(s$aandeel[s$taxon == "A" & s$kenmerk == "Saprobie"], c(0.6, 0.4))
  expect_false("C" %in% s$taxon)
})

test_that("mf_profile averages over the taxa with an indication", {
  taxa <- data.frame(meetobject = "P", jaar = 2025, taxon = c("A", "B", "X", "A"))
  p <- mf_profile(taxa, mf_taxon_shares(ebeo))
  sap <- p[p$kenmerk == "Saprobie", ]
  expect_equal(sap$aandeel[sap$categorie == "Oligosaproob"], 0.3)
  expect_equal(sap$aandeel[sap$categorie == "Polysaproob"], 0.5)
  expect_equal(unique(sap$n_taxa), 3L)
  expect_equal(unique(sap$n_met_indicatie), 2L)
})
