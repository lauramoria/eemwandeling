#' Water quality data from the Waterkwaliteitsportaal (WKP)
#'
#' Helpers to download measurements from the WKP download module
#' (<https://wkp.rws.nl/downloadmodule>), select the parameters that matter for
#' the walk (total nitrogen and phosphorus, nitrate, phosphate, E. coli and
#' imidacloprid), link measuring points to the stops and summarise them against
#' the KRW (Water Framework Directive) goals of the water body.
#'
#' The data belong to the water managers (here Waterschap Vallei en Veluwe);
#' the Informatiehuis Water publishes them as open data.
#'
#' @name wkp
NULL

wkp_api <- "https://wkp.rws.nl/api/v1/data-downloads"

#' WKP subject ids used here (from `options/themes-and-subjects`)
#' @export
wkp_subjects <- c(meetgegevens_ow = 15L, krw_doelen = 8L, krw_toetsresultaten = 12L)

#' Parameters kept from the measurement files
#'
#' One row per parameter: the Aquo `ParameterCode`, the allowed
#' `HoedanigheidCode`s and a short Dutch label.
#' @export
wkp_parameters <- data.frame(
  parameter = c("Ntot", "Ptot", "NO3", "PO4", "E_COLI", "imdcpd"),
  label = c("stikstof totaal", "fosfor totaal", "nitraat", "fosfaat (ortho)",
            "E. coli", "imidacloprid"),
  stringsAsFactors = FALSE
)

#' Reference values that are not in the KRW goal file
#'
#' Imidacloprid: JG-MKN and MAC-MKN as used by the WKP in the KRW assessment
#' (SGBP 2022-2027). Nitrate: Nitrates Directive limit of 50 mg NO3/l,
#' expressed as N (50 * 14.007 / 62.004 = 11.3 mg N/l).
#' @export
wkp_reference <- data.frame(
  parameter = c("imdcpd", "imdcpd", "NO3"),
  statistic = c("jaargemiddelde", "maximum", "maximum"),
  norm = c(0.0083, 0.2, 11.3),
  unit = c("ug/l", "ug/l", "mg N/l"),
  source = c("KRW JG-MKN (SGBP 2022-2027, WKP toetsresultaten)",
             "KRW MAC-MKN (SGBP 2022-2027, WKP toetsresultaten)",
             "Nitraatrichtlijn 91/676/EEG, 50 mg NO3/l"),
  stringsAsFactors = FALSE
)

#' Download and unzip one WKP dataset
#'
#' Posts a request to the WKP download module and unzips the result into
#' `dest_dir/<subject>_<year>/`. An existing, non-empty folder is reused.
#'
#' @param subject_id WKP subject id, see [wkp_subjects].
#' @param year Measuring or reporting year.
#' @param area_name Water manager, e.g. `"Waterschap Vallei en Veluwe"`.
#' @param dest_dir Folder for the downloads.
#' @param area_level `"waterbeheerder"` (default), `"provincie"`,
#'   `"stroomgebiedsdistrict"` or `"nederland"`.
#' @return Paths of the CSV files.
#' @export
wkp_download <- function(subject_id, year, area_name, dest_dir,
                         area_level = "waterbeheerder") {
  out <- file.path(dest_dir, sprintf("%s_%s", subject_id, year))
  csvs <- list.files(out, pattern = "\\.csv$", full.names = TRUE)
  if (length(csvs) > 0) return(csvs)
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  body <- list(list(subjectId = subject_id, year = year,
                    areaLevel = area_level, areaName = area_name))
  zip <- tempfile(fileext = ".zip")
  httr2::request(paste0(wkp_api, "/download")) |>
    httr2::req_user_agent("eemwandeling-wkp/1.0") |>
    httr2::req_headers(Accept = "application/zip") |>
    httr2::req_body_json(body, auto_unbox = TRUE) |>
    httr2::req_timeout(900) |>
    httr2::req_retry(max_tries = 3) |>
    httr2::req_perform(path = zip)
  utils::unzip(zip, exdir = out)
  unlink(zip)
  list.files(out, pattern = "\\.csv$", full.names = TRUE)
}

#' Read a WKP CSV file
#'
#' WKP files are semicolon separated, UTF-8 with BOM, decimal point. All
#' columns are read as text; convert what you need.
#'
#' @param path Path to the CSV file.
#' @return A data frame.
#' @export
wkp_read_csv <- function(path) {
  # read bytes as UTF-8 without re-encoding (fileEncoding fails in a C locale)
  x <- utils::read.csv(path, sep = ";", colClasses = "character",
                       encoding = "UTF-8", na.strings = "", check.names = FALSE)
  names(x)[1] <- sub("^\ufeff", "", names(x)[1])
  x
}

#' Keep the walk's parameters and make values numeric
#'
#' Values below the detection limit (`Limietsymbool` "<") are set to half the
#' reported limit in `waarde_calc`, as in the KRW assessment; the reported
#' value stays in `waarde`.
#'
#' @param meetwaarden Data frame from [wkp_read_csv()] of a `Meetwaarden` file.
#' Identical values of the same point, date, parameter and form are kept once.
#'
#' @return Data frame with one row per measurement.
#' @export
wkp_select <- function(meetwaarden) {
  x <- meetwaarden[meetwaarden$ParameterCode %in% wkp_parameters$parameter, ,
                   drop = FALSE]
  # E. coli is reported both as a count per volume and as a concentration
  x <- x[x$GrootheidCode %in% c("CONCTTE", "AANTPVLME"), , drop = FALSE]
  waarde <- as.numeric(x$Numeriekewaarde)
  below <- !is.na(x$Limietsymbool) & x$Limietsymbool == "<"
  data.frame(
    meetobject = x$MeetobjectCode,
    # sampling date; some rows only carry the start date of the result
    datum = as.Date(ifelse(is.na(x$Monsterophaaldatum), x$Begindatum, x$Monsterophaaldatum)),
    parameter = x$ParameterCode,
    hoedanigheid = x$HoedanigheidCode,
    eenheid = x$EenheidCode,
    limiet = ifelse(is.na(x$Limietsymbool), "", x$Limietsymbool),
    waarde = waarde,
    waarde_calc = ifelse(below, waarde / 2, waarde),
    kwaliteitsoordeel = x$KwaliteitsoordeelCode,
    stringsAsFactors = FALSE
  ) |>
    # E. coli comes twice per sample (count and concentration): keep one
    dplyr::distinct(.data$meetobject, .data$datum, .data$parameter,
                    .data$hoedanigheid, .data$waarde, .keep_all = TRUE)
}

#' Measuring points near the stops
#'
#' Lists every measuring point within `max_dist` metres of a stop (RD New
#' coordinates) and marks per stop one "main" point: the nearest point in a
#' stream or river (KRW water type R...) with total N or total P in at least
#' `min_years` different years; if there is none, the nearest point of any
#' type with that many years. The walk follows the brooks and the Eem, so a
#' ditch or polder water nearby says less about the stop.
#'
#' @param stops Data frame with `id`, `x_rd`, `y_rd`.
#' @param meetobjecten Data frame with `meetobject`, `x`, `y`, `krw_watertype`
#'   and `jaren_nutrienten` (number of years with Ntot or Ptot).
#' @param max_dist Search radius in metres.
#' @param min_years Minimum number of years for a main point.
#' @return Data frame: stop id, meetobject, afstand_m, hoofdmeetpunt (logical).
#' @export
wkp_link_stops <- function(stops, meetobjecten, max_dist = 2000, min_years = 2) {
  rows <- lapply(seq_len(nrow(stops)), function(i) {
    d <- sqrt((meetobjecten$x - stops$x_rd[i])^2 + (meetobjecten$y - stops$y_rd[i])^2)
    keep <- which(!is.na(d) & d <= max_dist)
    if (length(keep) == 0) return(NULL)
    out <- data.frame(stop = stops$id[i], meetobject = meetobjecten$meetobject[keep],
                      afstand_m = round(d[keep]), stringsAsFactors = FALSE)
    out <- out[order(out$afstand_m), , drop = FALSE]
    idx <- match(out$meetobject, meetobjecten$meetobject)
    enough <- meetobjecten$jaren_nutrienten[idx] >= min_years
    flowing <- grepl("^R", meetobjecten$krw_watertype[idx])
    out$hoofdmeetpunt <- FALSE
    main <- if (any(enough & flowing)) which(enough & flowing)[1] else which(enough)[1]
    if (length(main) == 1 && !is.na(main)) out$hoofdmeetpunt[main] <- TRUE
    out
  })
  do.call(rbind, rows)
}

#' Class of a value against the KRW goal of its water body
#'
#' @param value Numeric values.
#' @param upper Upper bounds of the classes, in order (goed, matig,
#'   ontoereikend); above the last bound is "slecht".
#' @return Character vector of class names (`NA` when value or bounds miss).
#' @export
krw_class <- function(value, upper) {
  labels <- c("goed", "matig", "ontoereikend", "slecht")
  if (length(upper) != 3 || anyNA(upper)) return(rep(NA_character_, length(value)))
  idx <- findInterval(value, upper, left.open = TRUE) + 1
  out <- labels[idx]
  out[is.na(value)] <- NA_character_
  out
}

#' Summarise measurements per point, year and parameter
#'
#' Computes the number of samples, the annual mean, the summer mean (April to
#' September, the KRW statistic for total N and P), the maximum and the number
#' of values below the detection limit.
#'
#' @param values Data frame from [wkp_select()].
#' @return Data frame with one row per meetobject, jaar, parameter, hoedanigheid.
#' @export
wkp_summarise <- function(values) {
  values$jaar <- as.integer(format(values$datum, "%Y"))
  values$zomer <- as.integer(format(values$datum, "%m")) %in% 4:9
  values |>
    dplyr::group_by(.data$meetobject, .data$jaar, .data$parameter,
                    .data$hoedanigheid, .data$eenheid) |>
    dplyr::summarise(
      n = dplyr::n(),
      n_onder_detectiegrens = sum(.data$limiet == "<"),
      jaargemiddelde = mean(.data$waarde_calc, na.rm = TRUE),
      n_zomer = sum(.data$zomer),
      zomergemiddelde = if (any(.data$zomer)) mean(.data$waarde_calc[.data$zomer], na.rm = TRUE) else NA_real_,
      maximum = max(.data$waarde, na.rm = TRUE),
      .groups = "drop"
    )
}

#' Add the KRW goals and other reference values to a summary
#'
#' Total N and P: summer mean against the goal classes of the water body the
#' point lies in (KRW-doelen file). Imidacloprid: annual mean and maximum
#' against JG-MKN and MAC-MKN. Nitrate (as N): maximum against the Nitrates
#' Directive. Other parameters get no norm.
#'
#' @param summary Data frame from [wkp_summarise()] with an extra column
#'   `waterlichaam` (code of the water body, may be `NA`).
#' @param doelen Data frame from [wkp_read_csv()] of a KRW-doelen file.
#' @return `summary` with columns `toetswaarde`, `statistiek`, `norm_goed`,
#'   `klasse` and `norm_bron`.
#' @export
wkp_assess <- function(summary, doelen) {
  summary$statistiek <- NA_character_
  summary$toetswaarde <- NA_real_
  summary$norm_goed <- NA_real_
  summary$klasse <- NA_character_
  summary$norm_bron <- NA_character_

  nutr <- which(summary$parameter %in% c("Ntot", "Ptot"))
  for (i in nutr) {
    d <- doelen[doelen$WaterlichaamCode %in% summary$waterlichaam[i] &
                  doelen$KRWkwaliteitselementCode == summary$parameter[i], , drop = FALSE]
    upper <- as.numeric(d$BovengrensWaarde[match(c("goed", "matig", "ontoereikend"),
                                                 d$Classificatie)])
    summary$statistiek[i] <- "zomergemiddelde"
    summary$toetswaarde[i] <- summary$zomergemiddelde[i]
    summary$norm_goed[i] <- upper[1]
    summary$klasse[i] <- krw_class(summary$zomergemiddelde[i], upper)
    if (nrow(d) > 0) {
      summary$norm_bron[i] <- paste0("KRW-doel ", d$WaterlichaamNaam[1], " (",
                                     d$WaterlichaamKRWwatertypeCode[1], "), ",
                                     d$KRWdoelensetOmschrijving[1])
    }
  }

  imi <- which(summary$parameter == "imdcpd")
  summary$statistiek[imi] <- "jaargemiddelde"
  summary$toetswaarde[imi] <- summary$jaargemiddelde[imi]
  summary$norm_goed[imi] <- wkp_reference$norm[1]
  summary$klasse[imi] <- ifelse(summary$jaargemiddelde[imi] <= wkp_reference$norm[1],
                                "voldoet", "voldoet niet")
  summary$norm_bron[imi] <- wkp_reference$source[1]

  no3 <- which(summary$parameter == "NO3" & summary$hoedanigheid %in% c("N", "Nnf"))
  summary$statistiek[no3] <- "maximum"
  summary$toetswaarde[no3] <- summary$maximum[no3]
  summary$norm_goed[no3] <- wkp_reference$norm[3]
  summary$klasse[no3] <- ifelse(summary$maximum[no3] <= wkp_reference$norm[3],
                                "voldoet", "voldoet niet")
  summary$norm_bron[no3] <- wkp_reference$source[3]
  summary
}
