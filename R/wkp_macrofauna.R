#' Macrofauna per measuring point, grouped with the EBEO dataset
#'
#' Helpers for step 18: link the macrofauna taxa of the water board's samples
#' to their preferences in the EBEO dataset (WKP subject 50 "Milieu- en
#' habitatvoorkeuren") for flow (stroming), organic load (saprobie), nutrient
#' level (trofie), acidity (zuurgraad) and substrate (substraat), and compute
#' per sample year the share of the taxa in each category.
#'
#' Every taxon counts once per year (presence, not abundance). A taxon with a
#' spread over categories (EBEO "Verdeling (10)", ten points over the
#' categories) contributes its points / 10; a taxon with more categories
#' marked (substrate) is split evenly. Taxa that are not in the EBEO dataset
#' (often families or genera, such as Tubificidae) give no indication and
#' are counted apart.
#'
#' @name wkp_macrofauna
NULL

#' The EBEO traits used, with their categories in a fixed order
#' @export
mf_traits <- list(
  Stroming = c("Rheobiont", "Rheofiel", "Indifferent", "Limnofiel"),
  Saprobie = c("Oligosaproob", "B-mesosaproob", "A-mesosaproob", "Polysaproob"),
  Trofie = c("Oligotroof", "Meso-oligotroof", "Mesotroof", "Meso-eutroof", "Eutroof"),
  Zuurgraad = c("Zuur", "Zwak zuur", "Neutraal", "Basisch"),
  Substraat = c("Stenen", "Grind (fijn, matig & grof)", "Zand (fijn & grof)", "Klei & leem",
                "Slib", "Fijne detritus", "Grove detritus", "Hout", "Waterplanten")
)

#' Share of each category per taxon
#'
#' @param ebeo Data frame from [wkp_read_csv()] of the EBEO dataset.
#' @return Data frame: taxon, kenmerk, categorie, aandeel (shares of one
#'   taxon and trait add up to 1).
#' @export
mf_taxon_shares <- function(ebeo) {
  x <- ebeo[ebeo$Taxontype == "Macrofauna" & ebeo$Kenmerk %in% names(mf_traits), , drop = FALSE]
  x$waarde <- suppressWarnings(as.numeric(x$Waarde))
  x <- x[!is.na(x$waarde) & x$waarde > 0, , drop = FALSE]
  x |>
    dplyr::group_by(.data$Taxonnaam, .data$Kenmerk) |>
    dplyr::mutate(aandeel = .data$waarde / sum(.data$waarde)) |>
    dplyr::ungroup() |>
    dplyr::transmute(taxon = .data$Taxonnaam, kenmerk = .data$Kenmerk,
                     categorie = .data$Categorie, aandeel = .data$aandeel) |>
    as.data.frame()
}

#' Shares of the categories per point and year
#'
#' @param taxa Data frame with meetobject, jaar and taxon (one row per taxon
#'   found; duplicates are dropped).
#' @param shares Data frame from [mf_taxon_shares()].
#' @return Data frame: meetobject, jaar, kenmerk, categorie, aandeel (of the
#'   taxa with an indication), n_taxa, n_met_indicatie.
#' @export
mf_profile <- function(taxa, shares) {
  taxa <- dplyr::distinct(taxa, .data$meetobject, .data$jaar, .data$taxon)
  n <- dplyr::count(taxa, .data$meetobject, .data$jaar, name = "n_taxa")
  j <- dplyr::inner_join(taxa, shares, by = "taxon", relationship = "many-to-many")
  ind <- j |>
    dplyr::distinct(.data$meetobject, .data$jaar, .data$kenmerk, .data$taxon) |>
    dplyr::count(.data$meetobject, .data$jaar, .data$kenmerk, name = "n_met_indicatie")
  j |>
    dplyr::group_by(.data$meetobject, .data$jaar, .data$kenmerk, .data$categorie) |>
    dplyr::summarise(som = sum(.data$aandeel), .groups = "drop") |>
    dplyr::left_join(ind, by = c("meetobject", "jaar", "kenmerk")) |>
    dplyr::mutate(aandeel = .data$som / .data$n_met_indicatie) |>
    dplyr::left_join(n, by = c("meetobject", "jaar")) |>
    dplyr::select("meetobject", "jaar", "kenmerk", "categorie", "aandeel", "n_taxa", "n_met_indicatie") |>
    as.data.frame()
}
