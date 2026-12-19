#' Water plants per measuring point, classed with the KRW species lists
#'
#' Helpers for step 17: read the vegetation records of the water board from
#' the WKP measurement files, give each species an abundance class (1 scarce,
#' 2 frequent, 3 dominant), a growth form (EBEO dataset) and a score from the
#' KRW species list of the water type of the point ("Overige waterflora,
#' deelmaatlat soortensamenstelling"), and count the species per quality
#' class. The figure follows the layout "number of species per quality class,
#' emergent and submerged plants apart, with the median cover behind".
#'
#' Sources (all from the WKP download module):
#' - species lists, score per abundance class and conversion table:
#'   subject 52 "KRW-maatlatten 2018 - Overige waterflora", version 2026;
#' - growth form per species: subject 50 "Milieu- en habitatvoorkeuren"
#'   (EBEO dataset), version 2025;
#' - vegetation records: subject 15 "Meetgegevens".
#'
#' @name wkp_flora
NULL

#' Quality class of a species from its score
#'
#' The same thresholds as used before for ditches (score 2 or more: desired;
#' 0 or 1: less desired; negative: undesired, mostly species that grow
#' rampant at high cover). Species not on the list of the water type get
#' their own class.
#'
#' @param score Numeric scores (`NA`: not on the list).
#' @param desired Lowest score that counts as desired.
#' @return Character vector.
#' @export
flora_class <- function(score, desired = 2) {
  out <- ifelse(score < 0, "ongewenst", ifelse(score < desired, "minder gewenst", "gewenst"))
  out[is.na(score)] <- "niet op de soortenlijst"
  out
}

#' Abundance class from a cover value
#'
#' @param value Cover value.
#' @param form `HoedanigheidCode`: `"NVT"` for percent, `"TansleyS"` or
#'   `"BraunBS"` for a scale.
#' @param conversion Conversion table (subject 52, "conversietabel soorten
#'   macrofyten in opnamen") with `Abundatieklasse`, `Hoedanigheid.code`,
#'   `Numeriekewaarde_vanaf` and `Numeriekewaarde_tm`.
#' @return Integer abundance class (1-3), `NA` when it cannot be converted.
#' @export
flora_abundance <- function(value, form, conversion) {
  conv <- conversion
  conv$from <- as.numeric(conv$Numeriekewaarde_vanaf)
  conv$to <- as.numeric(conv$Numeriekewaarde_tm)
  vapply(seq_along(value), function(i) {
    c <- conv[conv$Hoedanigheid.code == form[i] & value[i] >= conv$from &
                value[i] <= conv$to + 1e-6, , drop = FALSE]
    if (is.na(value[i]) || nrow(c) == 0) return(NA_integer_)
    as.integer(c$Abundatieklasse[1])
  }, integer(1))
}

#' Species name at species level
#'
#' Drops subspecies, varieties and additions in brackets.
#'
#' @param x Taxon names.
#' @return Character vector.
#' @export
flora_species <- function(x) {
  trimws(sub(" (ssp\\.|subsp\\.|var\\.|f\\.|\\[|\\().*$", "", x))
}

#' Growth form per species from the EBEO dataset
#'
#' The EBEO dataset spreads a species over growth forms (percentages). The
#' form with the largest share is used, grouped into emergent (emers and
#' bank plants), submerged and floating (floating leaves, duckweed, floating
#' algae beds).
#'
#' @param ebeo Data frame from [wkp_read_csv()] of the EBEO dataset.
#' @return Data frame: taxon, groeivorm.
#' @export
flora_growth_form <- function(ebeo) {
  g <- ebeo[ebeo$Taxontype == "Macrofyten" & ebeo$Kenmerk == "Groeivorm", , drop = FALSE]
  g$share <- suppressWarnings(as.numeric(g$Waarde))
  g <- g[!is.na(g$share) & g$share > 0, , drop = FALSE]
  g <- g[order(g$Taxonnaam, -g$share), , drop = FALSE]
  g <- g[!duplicated(g$Taxonnaam), , drop = FALSE]
  group <- c(Emers = "emers", Oever = "emers", Submers = "ondergedoken",
             Drijfblad = "drijvend", Kroos = "drijvend", Flab = "drijvend")
  data.frame(taxon = g$Taxonnaam, groeivorm = unname(group[g$Categorie]),
             stringsAsFactors = FALSE)
}

#' Growth form of taxa that are missing from the EBEO list
#'
#' For a genus (or a species not in the list) the growth form of the genus
#' itself is used when listed, otherwise the most common growth form among
#' the species of that genus in the EBEO dataset.
#'
#' @param taxon Taxon names.
#' @param growth Data frame from [flora_growth_form()].
#' @return Character vector of growth forms (`NA` when the genus is unknown).
#' @export
flora_genus_form <- function(taxon, growth) {
  genus <- sub(" .*$", "", taxon)
  growth_genus <- sub(" .*$", "", growth$taxon)
  vapply(genus, function(g) {
    own <- growth$groeivorm[growth$taxon == g]
    if (length(own)) return(own[1])
    f <- growth$groeivorm[growth_genus == g]
    if (!length(f)) return(NA_character_)
    names(sort(table(f), decreasing = TRUE))[1]
  }, character(1), USE.NAMES = FALSE)
}

#' Category of a species on the KRW species list of a water type
#'
#' R types have one list; for M types (ditches, canals, lakes) helophytes
#' (emergent) and hydrophytes (water plants) have separate lists. Taxa that
#' are not on the list themselves get the category of their genus when the
#' genus is on the list ("lower taxa are judged together").
#'
#' @param taxon Species names (see [flora_species()]).
#' @param groeivorm Growth form per taxon (`"emers"`, `"ondergedoken"`,
#'   `"drijvend"` or `NA`).
#' @param type KRW water type of the point, e.g. `"R5"`.
#' @param lists Named list with data frames `R`, `helofyten` and
#'   `hydrofyten` (columns `Biotaxon` plus one column per water type).
#' @return Integer category (1-5) or `NA`.
#' @export
flora_category <- function(taxon, groeivorm, type, lists) {
  pick <- function(tab, tx) {
    if (!type %in% names(tab)) return(NA_integer_)
    cat <- suppressWarnings(as.integer(tab[[type]][match(tx, tab$Biotaxon)]))
    genus <- sub(" .*$", "", tx)
    miss <- is.na(cat)
    cat[miss] <- suppressWarnings(as.integer(tab[[type]][match(genus[miss], tab$Biotaxon)]))
    cat
  }
  if (grepl("^R", type)) return(pick(lists$R, taxon))
  emers <- !is.na(groeivorm) & groeivorm == "emers"
  out <- pick(lists$hydrofyten, taxon)
  out[emers] <- pick(lists$helofyten, taxon[emers])
  # a species missing from its own list may be on the other one
  alt <- is.na(out)
  out[alt & emers] <- pick(lists$hydrofyten, taxon[alt & emers])
  out[alt & !emers] <- pick(lists$helofyten, taxon[alt & !emers])
  out
}

#' Score of a category at an abundance class
#'
#' @param category Integer categories (1-5).
#' @param abundance Integer abundance classes (1-3).
#' @param group Maatlat group, e.g. `"Natuurlijke watertypen - rivieren"`.
#' @param scores Table "score per abundantieklasse" (subject 52).
#' @return Numeric scores (`NA` for missing categories).
#' @export
flora_score <- function(category, abundance, group, scores) {
  s <- scores[scores$Maatlatgroep == group, , drop = FALSE]
  vapply(seq_along(category), function(i) {
    if (is.na(category[i]) || is.na(abundance[i])) return(NA_real_)
    r <- s[as.integer(s$Categorie) == category[i], , drop = FALSE]
    if (nrow(r) == 0) return(NA_real_)
    as.numeric(r[[paste("Abundantieklasse", abundance[i])]][1])
  }, numeric(1))
}
