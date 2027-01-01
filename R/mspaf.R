#' Toxic pressure of substance mixtures (msPAF, key factor Toxicity)
#'
#' Turns measured concentrations from the Waterkwaliteitsportaal into the
#' mixture toxic pressure msPAF, following the chemistry track of the Dutch
#' key factor Toxicity (sleutelfactor Toxiciteit, SFTox version 2, STOWA).
#'
#' Per substance the potentially affected fraction of species (PAF) follows
#' from a species sensitivity distribution (SSD): a log-normal curve with a
#' midpoint `mu` (10-log of the median concentration in ug/l) and a slope
#' `sigma`. The SSD parameters come from the supplementary data of Posthuma
#' et al. (2019), "Species sensitivity distributions for use in environmental
#' protection, assessment, and management of aquatic ecosystems for 12 386
#' chemicals", Environmental Toxicology and Chemistry 38(4), 905-917
#' (doi:10.1002/etc.4373), licence CC BY-NC 4.0. The file is not part of this
#' repository; see `docs/toxische_druk.md`.
#'
#' Two endpoints are used, as in SFTox: the chronic NOEC SSD (start of
#' hindrance) and the acute EC50 SSD (serious effects). Within a group of
#' substances with the same mode of action the concentrations are added
#' (concentration addition, through hazard units); between groups the
#' fractions are combined as independent actions (response addition).
#'
#' @name mspaf
#' @keywords internal
NULL

#' Substances that also occur naturally
#'
#' SFTox warns that the toxic pressure of naturally occurring substances
#' (metals, major ions) may reflect the natural background of a water body
#' rather than human influence, and that the assessor has to judge this per
#' water body. These are reported apart from the other substances.
#'
#' @export
mspaf_natural <- c(
  "7429-90-5", "7439-89-6", "7439-95-4", "7439-96-5", "7439-97-6", "7439-92-1",
  "7440-02-0", "7440-09-7", "7440-22-4", "7440-23-5", "7440-24-6", "7440-28-0",
  "7440-31-5", "7440-33-7", "7440-36-0", "7440-38-2", "7440-39-3", "7440-41-7",
  "7440-43-9", "7440-47-3", "7440-48-4", "7440-50-8", "7440-61-1", "7440-62-2",
  "7440-66-6", "7440-70-2", "7782-49-2", "13494-80-9", "7782-44-7",
  "14797-55-8", "14797-65-0", "14798-03-9", "14808-79-8", "16887-00-6",
  "14265-44-2", "7664-41-7", "7726-95-6", "16984-48-8"
)

#' Is an SSD good enough to use?
#'
#' The four-digit quality score of the SSD data describes, in order, whether
#' the full SSD is available, how many taxa were evaluated, whether the data
#' were measured and how far they were extrapolated. Only SSDs with both
#' parameters, more than five taxa and measured or lightly extrapolated data
#' are used here, which follows the SFTox rule to use good SSDs only.
#'
#' @param code Quality score (number or text), one per substance.
#' @return Logical vector.
#' @export
mspaf_quality_ok <- function(code) {
  d <- suppressWarnings(as.integer(code))
  s <- ifelse(is.na(d), NA_character_, formatC(d, width = 4, flag = "0"))
  ok <- !is.na(s) &
    substr(s, 1, 1) == "1" &
    substr(s, 2, 2) %in% c("1", "2") &
    substr(s, 3, 3) %in% c("1", "2")
  ok
}

#' Read the SSD parameters
#'
#' @param path Excel file with the supplementary SSD data (sheet
#'   `"AcuteEC50&ChronicNOEC SSD data"`).
#' @return Data frame with one row per substance: `cas`, `stof`, `moa` (mode
#'   of action), and per endpoint the SSD midpoint `mu`, slope `sigma`, the
#'   quality score as given (`q`) and whether the SSD is good enough (`ok`).
#' @export
mspaf_ssd <- function(path) {
  x <- readxl::read_excel(path, sheet = "AcuteEC50&ChronicNOEC SSD data",
                          guess_max = 20000)
  num <- function(col) suppressWarnings(as.numeric(x[[col]]))
  out <- data.frame(
    cas = trimws(as.character(x[["CAS"]])),
    stof = as.character(x[["Substance"]]),
    moa = as.character(x[["PrimaryMoA"]]),
    mu_ec50 = num("10LogSSDMedianConcentration(ug/L)-MuAcute EC50"),
    sigma_ec50 = num("10LogSSDSlope(ug/L)-SigmaAcute EC50"),
    q_ec50 = as.character(x[["QualityScore-Acute EC50"]]),
    ok_ec50 = mspaf_quality_ok(x[["QualityScore-Acute EC50"]]),
    mu_noec = num("10LogSSDMedianConcentration(ug/L)-MuChronic NOEC"),
    sigma_noec = num("10LogSSDSlope(ug/L)-SigmaChronic NOEC"),
    q_noec = as.character(x[["QualityScore-Chronic NOEC"]]),
    ok_noec = mspaf_quality_ok(x[["QualityScore-Chronic NOEC"]]),
    stringsAsFactors = FALSE
  )
  out$ok_ec50 <- out$ok_ec50 & is.finite(out$mu_ec50) & is.finite(out$sigma_ec50) &
    out$sigma_ec50 > 0
  out$ok_noec <- out$ok_noec & is.finite(out$mu_noec) & is.finite(out$sigma_noec) &
    out$sigma_noec > 0
  out[!is.na(out$cas) & out$cas != "", , drop = FALSE]
}

#' Concentrations from the WKP measurement file
#'
#' Keeps surface water concentrations with a CAS number in ug/l, mg/l or
#' ng/l, converts them to ug/l and drops values marked as missing by the
#' water manager. Values below the detection limit keep their limit symbol;
#' [mspaf_mixture()] leaves them out, as the SFTox calculation tool does.
#'
#' @param x Data frame from [wkp_read_csv()].
#' @return Data frame: `meetobject`, `datum`, `cas`, `parameter`, `stofnaam`,
#'   `hoedanigheid`, `limiet`, `waarde` (ug/l).
#' @export
mspaf_values_select <- function(x) {
  factor_ug <- c("ug/l" = 1, "mg/l" = 1000, "ng/l" = 0.001)
  keep <- x$GrootheidCode == "CONCTTE" &
    !is.na(x$ParameterCASnummer) & x$ParameterCASnummer != "" &
    tolower(x$EenheidCode) %in% names(factor_ug) &
    (is.na(x$KwaliteitsoordeelCode) | !x$KwaliteitsoordeelCode %in% c("99", "999999999999"))
  x <- x[which(keep), , drop = FALSE]
  waarde <- suppressWarnings(as.numeric(x$Numeriekewaarde)) *
    unname(factor_ug[tolower(x$EenheidCode)])
  out <- data.frame(
    meetobject = x$MeetobjectCode,
    datum = as.Date(x$Monsterophaaldatum),
    cas = trimws(x$ParameterCASnummer),
    parameter = x$ParameterCode,
    stofnaam = x$ParameterOmschrijving,
    hoedanigheid = x$HoedanigheidCode,
    limiet = ifelse(is.na(x$Limietsymbool), "", x$Limietsymbool),
    waarde = waarde,
    stringsAsFactors = FALSE
  )
  out <- out[is.finite(out$waarde) & out$waarde >= 0 & !is.na(out$datum), , drop = FALSE]
  out[out$waarde < 1e9, , drop = FALSE]
}

#' Read the concentrations of a few measuring points from a large WKP file
#'
#' @param path Measurement file.
#' @param points Measuring point codes to keep.
#' @param chunk Lines read at a time.
#' @return Data frame from [mspaf_values_select()].
#' @export
mspaf_read <- function(path, points, chunk = 200000L) {
  con <- file(path, open = "r")
  on.exit(close(con))
  header <- readLines(con, n = 1L, warn = FALSE, encoding = "UTF-8")
  pattern <- paste0(";(", paste(points, collapse = "|"), ");")
  parts <- list()
  repeat {
    lines <- readLines(con, n = chunk, warn = FALSE, encoding = "UTF-8")
    if (length(lines) == 0) break
    keep <- lines[grepl(pattern, lines, useBytes = TRUE)]
    if (length(keep) == 0) next
    tmp <- tempfile(fileext = ".csv")
    writeLines(c(header, keep), tmp, useBytes = TRUE)
    x <- wkp_read_csv(tmp)
    unlink(tmp)
    parts[[length(parts) + 1]] <- mspaf_values_select(
      x[x$MeetobjectCode %in% points, , drop = FALSE])
  }
  if (length(parts) == 0) {
    return(mspaf_values_select(wkp_read_csv(textConnection(header))))
  }
  do.call(rbind, parts)
}

#' Keep one form per sample and substance
#'
#' A substance can be reported both filtered (`nf`) and unfiltered. SFTox
#' asks not to enter a substance twice and to prefer the filtered value.
#'
#' @param values Data frame from [mspaf_values_select()].
#' @return `values` with one row per sample, substance and date.
#' @export
mspaf_one_form <- function(values) {
  if (nrow(values) == 0) return(values)
  rank <- ifelse(values$hoedanigheid %in% c("nf", "Nnf", "Pnf"), 1L, 2L)
  o <- order(values$meetobject, values$datum, values$cas, rank, -values$waarde)
  v <- values[o, , drop = FALSE]
  dup <- duplicated(v[, c("meetobject", "datum", "cas")])
  v[!dup, , drop = FALSE]
}

#' Potentially affected fraction of species for one substance
#'
#' @param conc Concentration in ug/l.
#' @param mu SSD midpoint (10-log of the median concentration in ug/l).
#' @param sigma SSD slope.
#' @return Fraction between 0 and 1.
#' @export
mspaf_paf <- function(conc, mu, sigma) {
  n <- length(conc)
  mu <- rep_len(mu, n)
  sigma <- rep_len(sigma, n)
  out <- rep(NA_real_, n)
  ok <- is.finite(conc) & conc > 0 & is.finite(mu) & is.finite(sigma) & sigma > 0
  out[ok] <- stats::pnorm((log10(conc[ok]) - mu[ok]) / sigma[ok])
  out
}

#' Mixture toxic pressure per sample
#'
#' Concentration addition within a mode of action (the concentrations are
#' expressed as hazard units, added, and read off an SSD whose slope is the
#' hazard-unit weighted mean of the group), response addition between modes
#' of action. Values below the detection limit are left out, as in the SFTox
#' calculation tool.
#'
#' @param values Data frame from [mspaf_one_form()].
#' @param ssd Data frame from [mspaf_ssd()].
#' @param endpoint `"noec"` (chronic) or `"ec50"` (acute).
#' @param exclude CAS numbers to leave out, for example
#'   [mspaf_natural].
#' @return Data frame: `meetobject`, `datum`, `mspaf`, `n_stoffen` (substances
#'   used), `stof_top` and `paf_top` (largest single contribution).
#' @export
mspaf_mixture <- function(values, ssd, endpoint = c("noec", "ec50"), exclude = NULL) {
  endpoint <- match.arg(endpoint)
  mu <- ssd[[paste0("mu_", endpoint)]]
  sigma <- ssd[[paste0("sigma_", endpoint)]]
  ok <- ssd[[paste0("ok_", endpoint)]]
  use <- data.frame(cas = ssd$cas, stof = ssd$stof, moa = ssd$moa,
                    mu = mu, sigma = sigma, stringsAsFactors = FALSE)[which(ok), , drop = FALSE]
  use <- use[!duplicated(use$cas), , drop = FALSE]
  v <- values[values$limiet == "" & values$waarde > 0, , drop = FALSE]
  if (!is.null(exclude)) v <- v[!v$cas %in% exclude, , drop = FALSE]
  v <- dplyr::inner_join(v, use, by = "cas")
  empty <- data.frame(meetobject = character(), datum = as.Date(character()),
                      mspaf = numeric(), n_stoffen = integer(),
                      stof_top = character(), paf_top = numeric(),
                      stringsAsFactors = FALSE)
  if (nrow(v) == 0) return(empty)
  # unknown mode of action: the SSD file repeats the CAS number there, so
  # every such substance forms a group of its own, which is response addition
  v$groep <- ifelse(is.na(v$moa) | v$moa == "", v$cas, v$moa)
  v$hu <- v$waarde / 10^v$mu
  v$paf_alleen <- mspaf_paf(v$waarde, v$mu, v$sigma)
  groups <- v |>
    dplyr::group_by(.data$meetobject, .data$datum, .data$groep) |>
    dplyr::summarise(sigma = stats::weighted.mean(.data$sigma, .data$hu),
                     hu = sum(.data$hu),
                     .groups = "drop")
  groups$paf <- mspaf_paf(groups$hu, 0, groups$sigma)
  per_sample <- groups |>
    dplyr::group_by(.data$meetobject, .data$datum) |>
    dplyr::summarise(mspaf = 1 - prod(1 - .data$paf), .groups = "drop")
  top <- v |>
    dplyr::arrange(.data$meetobject, .data$datum, dplyr::desc(.data$paf_alleen)) |>
    dplyr::group_by(.data$meetobject, .data$datum) |>
    dplyr::summarise(n_stoffen = dplyr::n(), stof_top = dplyr::first(.data$stofnaam),
                     paf_top = dplyr::first(.data$paf_alleen), .groups = "drop")
  out <- dplyr::left_join(per_sample, top, by = c("meetobject", "datum"))
  as.data.frame(out, stringsAsFactors = FALSE)
}

#' The five classes of chemical pollution
#'
#' Class boundaries of SFTox version 2 (STOWA): the chronic toxic pressure
#' sets the two protective classes, the acute toxic pressure the three
#' classes where effects are expected. Source: "Chemische verontreiniging en
#' ecologische toestand. Onderbouwing van de klassen-indeling voor
#' interpretatie van de sleutelfactor toxiciteit" (KIWK Toxiciteit, 2023).
#'
#' @param noec msPAF based on the chronic NOEC SSDs (fraction).
#' @param ec50 msPAF based on the acute EC50 SSDs (fraction).
#' @return Integer 1 (very good) to 5 (very high toxic pressure); `NA` when
#'   both are missing.
#' @export
mspaf_class <- function(noec, ec50) {
  n <- length(noec)
  out <- rep(NA_integer_, n)
  noec[is.na(noec)] <- 0
  ec50[is.na(ec50)] <- 0
  out[noec <= 0.005] <- 1L
  out[noec > 0.005 & noec <= 0.05] <- 2L
  out[noec > 0.05 & ec50 <= 0.005] <- 3L
  out[ec50 > 0.005 & ec50 <= 0.1] <- 4L
  out[ec50 > 0.1] <- 5L
  out
}

#' Labels and colours of the five classes
#'
#' @export
mspaf_classes <- data.frame(
  klasse = 1:5,
  label = c("zeer goed", "goed", "matige toxische druk", "hoge toxische druk",
            "zeer hoge toxische druk"),
  kleur = c("#1f6fb4", "#2e9b4f", "#f2c200", "#ef8a1f", "#d7352a"),
  stringsAsFactors = FALSE
)

#' Overview of the SSDs behind the calculation
#'
#' One row per substance that was measured, with the SSD parameters used, the
#' quality score of that SSD and whether the substance counts towards the
#' mixture toxic pressure. A substance counts when its SSD passes
#' [mspaf_quality_ok()] for at least one endpoint; measurements below the
#' detection limit are left out of the calculation, so the counts of
#' measurements above the limit tell how much a substance could contribute.
#'
#' @param values Data frame from [mspaf_read()] or [mspaf_one_form()].
#' @param ssd Data frame from [mspaf_ssd()].
#' @param groups Optional data frame with `cas` and `groep` (substance group).
#' @return Data frame, one row per CAS number, sorted by group and name.
#' @export
mspaf_ssd_table <- function(values, ssd, groups = NULL) {
  first_name <- function(x) names(sort(table(x), decreasing = TRUE))[1]
  out <- values |>
    dplyr::group_by(.data$cas) |>
    dplyr::summarise(
      stofnaam = first_name(.data$stofnaam),
      n_metingen = dplyr::n(),
      n_boven_meetgrens = sum(.data$limiet != "<"),
      n_punten = dplyr::n_distinct(.data$meetobject),
      .groups = "drop")
  s <- ssd[!duplicated(ssd$cas), , drop = FALSE]
  out <- dplyr::left_join(out, s[, c("cas", "stof", "moa", "mu_noec", "sigma_noec",
                                     "q_noec", "ok_noec", "mu_ec50", "sigma_ec50",
                                     "q_ec50", "ok_ec50")], by = "cas")
  out$ok_noec[is.na(out$ok_noec)] <- FALSE
  out$ok_ec50[is.na(out$ok_ec50)] <- FALSE
  out$ssd_bekend <- !is.na(out$stof)
  out$meegeteld <- out$ok_noec | out$ok_ec50
  out$natuurlijk <- out$cas %in% mspaf_natural
  out$groep <- if (is.null(groups)) NA_character_ else
    groups$groep[match(out$cas, groups$cas)]
  names(out)[names(out) == "stof"] <- "ssd_stofnaam"
  out <- out[, c("cas", "stofnaam", "groep", "natuurlijk", "n_metingen",
                 "n_boven_meetgrens", "n_punten", "ssd_bekend", "meegeteld",
                 "ssd_stofnaam", "moa", "mu_noec", "sigma_noec", "q_noec",
                 "ok_noec", "mu_ec50", "sigma_ec50", "q_ec50", "ok_ec50")]
  out[order(!out$meegeteld, out$groep, out$stofnaam), , drop = FALSE]
}
