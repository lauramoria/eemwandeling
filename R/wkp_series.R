#' Water quality time series per measuring point (WKP)
#'
#' Helpers for step 16: select the parameters of the time series layer of the
#' web map from WKP measurement files, choose one form (Aquo
#' `HoedanigheidCode`) per point and parameter, compute the N/P ratio per
#' sample and write a compact JSON file for the web map. Builds on the
#' download and read functions in `R/wkp.R`.
#'
#' @name wkp_series
NULL

#' Parameters of the time series layer
#'
#' One row per series. `grootheid` and `parameter` are Aquo codes (`NA`
#' parameter: the quantity alone, such as transparency); `vormen` lists the
#' accepted `HoedanigheidCode`s separated by `|`; `eenheid` is the unit
#' shown on the map. Depth and transparency are both shown in cm.
#' @export
wkp_series_parameters <- data.frame(
  key = c("ZICHT", "DIEPTE", "Ptot", "PO4", "Ntot", "NO3", "NH4", "NP", "O2", "O2S",
          "T", "pH", "OS", "Fe", "SO4", "Cl", "Ca", "EGV", "CHLFa", "KROOS"),
  grootheid = c("ZICHT", "DIEPTE", "CONCTTE", "CONCTTE", "CONCTTE", "CONCTTE", "CONCTTE", NA,
                "CONCTTE", "VERZDGGD", "T", "pH", "CONCTTE", "CONCTTE", "CONCTTE", "CONCTTE",
                "CONCTTE", "GELDHD", "CONCTTE", "BEDKG"),
  parameter = c(NA, NA, "Ptot", "PO4", "Ntot", "NO3", "NH4", NA, "O2", "O2", NA, NA, "OS",
                "Fe", "SO4", "Cl", "Ca", NA, "CHLFa", "KROOS"),
  vormen = c("NVT", "NVT", "P", "P|Pnf", "N", "N|Nnf", "N|Nnf", NA, "NVT", "NVT", "NVT",
             "NVT", "NVT", "NVT|nf", "NVT|nf", "NVT", "NVT|nf", "NVT|20oC|25oC|INSU", "NVT", "NVT"),
  label = c("doorzicht", "waterdiepte", "fosfor totaal", "orthofosfaat", "stikstof totaal",
            "nitraat", "ammonium", "N/P-verhouding", "zuurstof", "zuurstofverzadiging",
            "temperatuur", "zuurgraad (pH)", "zwevende stof", "ijzer", "sulfaat", "chloride",
            "calcium", "geleidbaarheid (EGV)", "chlorofyl-a", "kroosbedekking"),
  eenheid = c("cm", "cm", "mg P/l", "mg P/l", "mg N/l", "mg N/l", "mg N/l",
              "gewicht N / gewicht P", "mg/l", "%", "\u00b0C", "-", "mg/l", "mg/l", "mg/l",
              "mg/l", "mg/l", "mS/m", "\u00b5g/l", "% van het wateroppervlak"),
  stringsAsFactors = FALSE
)

#' Highest value that is still plausible, per parameter
#'
#' A few single measurements are so far out that they squeeze the rest of a
#' chart flat. These are left out of the time series; the limits are chosen
#' per parameter from what is physically possible (oxygen cannot stay far
#' above saturation) or from what the water board’s own range allows.
#' Everything that is not listed is kept as it is.
#'
#' @export
wkp_series_max <- c(NH4 = 50, O2 = 25, O2S = 250, pH = 11)

#' Lowest value that is still plausible, per parameter
#'
#' @export
wkp_series_min <- c(pH = 3)

#' Parameters whose highest percentile is left out
#'
#' For sulphate there is no single value that is impossible, but a handful of
#' very high measurements flatten the chart of every other point. The top
#' percentile of all measurements together is left out instead.
#'
#' @export
wkp_series_top_out <- c(SO4 = 0.99)

#' Leave out the highest values of a parameter
#'
#' @param values Data frame from [wkp_series_select()], of all points
#'   together.
#' @param top Named vector: parameter key to the quantile above which values
#'   are dropped (defaults to [wkp_series_top_out]).
#' @return `values` without those measurements, with the cut-off per
#'   parameter in attribute `"grens"`.
#' @export
wkp_series_cut_top <- function(values, top = wkp_series_top_out) {
  grens <- numeric(0)
  for (k in names(top)) {
    v <- values$waarde[values$key == k]
    if (length(v) < 100) next
    g <- unname(stats::quantile(v, top[[k]], na.rm = TRUE))
    grens[k] <- g
    values <- values[values$key != k | values$waarde <= g, , drop = FALSE]
  }
  attr(values, "grens") <- grens
  values
}

#' Factor to convert a length unit to centimetres
#'
#' @param unit Aquo `EenheidCode`.
#' @return Numeric factor (`NA` for other units).
#' @export
to_cm <- function(unit) {
  unname(c(mm = 0.1, cm = 1, dm = 10, m = 100)[unit])
}

#' Select the time series parameters from a WKP measurement file
#'
#' Keeps the rows of [wkp_series_parameters] (all forms listed there), makes
#' values numeric, drops missing values (quality code 99, "hiaat waarde"),
#' converts depth and transparency to cm and halves values
#' below the detection limit in `waarde_calc` (as in the KRW assessment).
#' Duplicates of point, date, parameter, form and value are kept once.
#'
#' @param meetwaarden Data frame from [wkp_read_csv()] of a `Meetwaarden` file.
#' @return Data frame: meetobject, datum, key, hoedanigheid, eenheid, limiet,
#'   waarde, waarde_calc.
#' @export
wkp_series_select <- function(meetwaarden) {
  p <- wkp_series_parameters[!is.na(wkp_series_parameters$grootheid), ]
  pkey <- ifelse(is.na(meetwaarden$ParameterCode), "", meetwaarden$ParameterCode)
  ref <- paste(p$grootheid, ifelse(is.na(p$parameter), "", p$parameter))
  idx <- match(paste(meetwaarden$GrootheidCode, pkey), ref)
  x <- meetwaarden[!is.na(idx), , drop = FALSE]
  idx <- idx[!is.na(idx)]
  forms <- strsplit(p$vormen[idx], "|", fixed = TRUE)
  ok <- vapply(seq_along(forms), function(i) x$HoedanigheidCode[i] %in% forms[[i]], logical(1))
  x <- x[ok, , drop = FALSE]
  key <- p$key[idx][ok]

  waarde <- suppressWarnings(as.numeric(x$Numeriekewaarde))
  # missing values: quality code 99 ("hiaat waarde") or the Aquo filler 999999999999
  waarde[x$KwaliteitsoordeelCode %in% "99" | waarde >= 999999999999] <- NA
  length_unit <- key %in% c("ZICHT", "DIEPTE")
  waarde[length_unit] <- waarde[length_unit] * to_cm(x$EenheidCode[length_unit])
  eenheid <- ifelse(length_unit, "cm", x$EenheidCode)
  below <- !is.na(x$Limietsymbool) & x$Limietsymbool == "<"
  datum <- ifelse(is.na(x$Monsterophaaldatum), x$Begindatum, x$Monsterophaaldatum)

  out <- data.frame(
    meetobject = x$MeetobjectCode,
    datum = as.Date(datum),
    key = key,
    hoedanigheid = x$HoedanigheidCode,
    eenheid = eenheid,
    limiet = ifelse(is.na(x$Limietsymbool), "", x$Limietsymbool),
    waarde = waarde,
    waarde_calc = ifelse(below, waarde / 2, waarde),
    stringsAsFactors = FALSE
  )
  out <- out[!is.na(out$waarde) & !is.na(out$datum), , drop = FALSE]
  hi <- wkp_series_max[out$key]
  lo <- wkp_series_min[out$key]
  out <- out[(is.na(hi) | out$waarde <= hi) & (is.na(lo) | out$waarde >= lo), , drop = FALSE]
  dplyr::distinct(out, .data$meetobject, .data$datum, .data$key,
                  .data$hoedanigheid, .data$waarde, .keep_all = TRUE)
}

#' Read the time series rows of a large WKP file in chunks
#'
#' Rijkswaterstaat files hold the whole country (over 100 MB a year). This
#' reads the file in blocks of lines and keeps only the rows of the given
#' measuring points, before [wkp_series_select()].
#'
#' @param path Path to a `Meetwaarden` CSV file.
#' @param points Measuring point codes (`MeetobjectCode`) to keep; `NULL`
#'   keeps all.
#' @param chunk Number of lines per block.
#' @return Data frame from [wkp_series_select()].
#' @export
wkp_series_read <- function(path, points = NULL, chunk = 200000L) {
  if (is.null(points)) return(wkp_series_select(wkp_read_csv(path)))
  # plain connection: re-encoding fails in a C locale; the bytes are UTF-8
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
    parts[[length(parts) + 1]] <- wkp_series_select(x[x$MeetobjectCode %in% points, , drop = FALSE])
  }
  if (length(parts) == 0) return(wkp_series_select(wkp_read_csv(textConnection(header))))
  do.call(rbind, parts)
}

#' Choose one form per point and parameter
#'
#' Some parameters come in more than one form (for example dissolved and
#' total iron, or conductivity at 20 or 25 degrees). Mixing them in one line
#' would suggest changes that are only a change of method, so per point and
#' parameter the form with the most measurements is kept.
#'
#' @param values Data frame from [wkp_series_select()].
#' @return `values` with one form per meetobject and key.
#' @export
wkp_series_one_form <- function(values) {
  best <- values |>
    dplyr::count(.data$meetobject, .data$key, .data$hoedanigheid) |>
    dplyr::arrange(.data$meetobject, .data$key, dplyr::desc(.data$n), .data$hoedanigheid) |>
    dplyr::distinct(.data$meetobject, .data$key, .keep_all = TRUE)
  dplyr::semi_join(values, best, by = c("meetobject", "key", "hoedanigheid"))
}

#' N/P ratio per sample
#'
#' Total nitrogen divided by total phosphorus (both in mg/l, so a ratio by
#' weight) for each point and date where both were measured above the
#' detection limit. Samples with a value below the limit are left out: half
#' the limit would give an arbitrary ratio.
#'
#' @param values Data frame from [wkp_series_select()].
#' @return Rows in the same layout with key `"NP"`.
#' @export
wkp_np_ratio <- function(values) {
  pick <- function(k) {
    v <- values[values$key == k & values$limiet != "<", c("meetobject", "datum", "waarde")]
    # one value per sample date
    stats::aggregate(waarde ~ meetobject + datum, data = v, FUN = mean)
  }
  n <- pick("Ntot")
  p <- pick("Ptot")
  if (nrow(n) == 0 || nrow(p) == 0) {
    return(values[0, , drop = FALSE])
  }
  np <- merge(n, p, by = c("meetobject", "datum"), suffixes = c("_n", "_p"))
  np <- np[np$waarde_p > 0, , drop = FALSE]
  ratio <- np$waarde_n / np$waarde_p
  data.frame(meetobject = np$meetobject, datum = np$datum, key = rep("NP", nrow(np)),
             hoedanigheid = rep("NVT", nrow(np)), eenheid = rep("-", nrow(np)),
             limiet = rep("", nrow(np)), waarde = ratio, waarde_calc = ratio,
             stringsAsFactors = FALSE)
}

#' Which parameters a point has, and which it lacks
#'
#' @param values Data frame with `meetobject` and `key` (after
#'   [wkp_np_ratio()] was added).
#' @param points Measuring point codes.
#' @return Data frame: meetobject, key, n (0 when the parameter is missing).
#' @export
wkp_series_inventory <- function(values, points) {
  grid <- expand.grid(meetobject = points, key = wkp_series_parameters$key,
                      stringsAsFactors = FALSE)
  n <- dplyr::count(values, .data$meetobject, .data$key)
  out <- dplyr::left_join(grid, n, by = c("meetobject", "key"))
  out$n[is.na(out$n)] <- 0L
  out
}

#' Build the JSON object of the time series layer
#'
#' @param points Data frame with one row per point: `meetobject`,
#'   `omschrijving`, `lon`, `lat`, `beheerder` and `bron` (source text).
#' @param values Data frame from [wkp_series_select()], one form per point,
#'   with the N/P ratio added.
#' @param meta List with `periode`, `opgehaald` and `bron` (texts for the
#'   layer).
#' @return A list, ready for [jsonlite::toJSON()] with `auto_unbox = TRUE`.
#' @export
wkp_series_json <- function(points, values, meta) {
  par <- wkp_series_parameters
  form_label <- c(nf = "opgelost", Nnf = "opgelost", Pnf = "opgelost",
                  INSU = "in het veld gemeten", `20oC` = "bij 20 \u00b0C",
                  `25oC` = "bij 25 \u00b0C")
  feats <- lapply(seq_len(nrow(points)), function(i) {
    pt <- points[i, ]
    v <- values[values$meetobject == pt$meetobject, , drop = FALSE]
    v <- v[order(v$datum), , drop = FALSE]
    reeksen <- list()
    for (k in par$key) {
      s <- v[v$key == k, , drop = FALSE]
      if (nrow(s) == 0) next
      vorm <- unique(s$hoedanigheid)[1]
      reeksen[[k]] <- list(
        d = I(format(s$datum, "%Y-%m-%d")),
        v = I(signif(s$waarde, 3)),
        o = I(which(s$limiet == "<") - 1L), # 0-based indices of values below the limit
        vorm = unname(form_label[vorm])
      )
      if (is.na(reeksen[[k]]$vorm)) reeksen[[k]]$vorm <- NULL
    }
    list(id = pt$meetobject, naam = pt$omschrijving, lat = round(pt$lat, 5),
         lon = round(pt$lon, 5), beheerder = pt$beheerder, bron = pt$bron,
         periode = paste(unique(format(range(v$datum), "%Y")), collapse = "\u2013"),
         r = reeksen)
  })
  list(
    periode = meta$periode, opgehaald = meta$opgehaald, bron = meta$bron,
    parameters = lapply(seq_len(nrow(par)), function(i) {
      list(key = par$key[i], label = par$label[i], eenheid = par$eenheid[i])
    }),
    punten = feats
  )
}

#' Measuring points of one water manager near the stops
#'
#' Reads the measuring object files of a WKP download, keeps the most recent
#' description per point and the points within `dist` metres of a stop. A
#' point whose code ends in `KRW` repeats a normal point at the same place
#' for the assessment; the normal point is kept.
#'
#' @param files Files of the download (the measuring object files are picked
#'   out).
#' @param stops Data frame with `x_rd` and `y_rd` of the stops.
#' @param dist Search radius in metres.
#' @return Data frame: `meetobject`, `omschrijving`, `x`, `y`.
#' @export
wkp_points_near_stops <- function(files, stops, dist) {
  objecten <- do.call(rbind, lapply(grep("Meetobjecten", files, value = TRUE), wkp_read_csv)) |>
    dplyr::arrange(dplyr::desc(.data$Meetjaar)) |>
    dplyr::distinct(.data$MeetobjectCode, .keep_all = TRUE) |>
    dplyr::transmute(meetobject = .data$MeetobjectCode, omschrijving = .data$Omschrijving,
                     x = as.numeric(.data$GeometriePuntX_RD), y = as.numeric(.data$GeometriePuntY_RD)) |>
    dplyr::filter(!is.na(.data$x), .data$x > 0)
  near <- vapply(seq_len(nrow(objecten)), function(i) {
    min(sqrt((stops$x_rd - objecten$x[i])^2 + (stops$y_rd - objecten$y[i])^2), na.rm = TRUE) <= dist
  }, logical(1))
  objecten <- objecten[near, , drop = FALSE]
  dup <- grepl("KRW$", objecten$meetobject) &
    sub("KRW$", "", objecten$meetobject) %in% objecten$meetobject
  objecten[!dup, , drop = FALSE]
}
