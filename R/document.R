# Step 09: route document (Markdown and Word) from the same tables as the map.
#
# Inputs : data/route_beschrijving.csv, data/water_en_mensen.csv,
#          output/Eemwandeling_route_vergelijking.csv,
#          output/Eemwandeling_controlepunten.csv,
#          output/Eemwandeling_lengteprofielen.csv, work/routes.gpkg
# Outputs: output/Eemwandeling_routeopties.md and .docx (needs pandoc:
#          https://pandoc.org; RStudio and Positron ship with it)

#' Is a value a non-empty string?
#'
#' @param x Value.
#' @return `TRUE` or `FALSE`.
filled <- function(x) {
  length(x) == 1 && !is.na(x) && nzchar(x)
}

#' Summary table of the three routes for one profile, as Markdown lines
#'
#' @param prof Profile name.
#' @param cfg Settings from [eem_config()].
#' @param desc Route descriptions (data/route_beschrijving.csv).
#' @param vgl Comparison table.
#' @param routes Routes table (no geometry needed).
#' @param prof_tbl Longitudinal profiles.
#' @return Character vector.
summary_table <- function(prof, cfg, desc, vgl, routes, prof_tbl) {
  codes <- names(cfg$routes)
  vp <- filter(vgl, profiel == prof)
  up <- \(r, col) vp[[col]][vp$deel != "Eem" & vp$route == r][1]
  eem <- \(col) vp[[col]][vp$deel == "Eem"][1]
  desc_name <- \(r) desc$naam[desc$route == r]
  rows <- list(
    "Tot Amersfoort (km)" = \(r) nl_num(up(r, "km")),
    "Totaal tot het Eemmeer (km)" = \(r) nl_num(routes$km[routes$profiel == prof & routes$route == r]),
    "waarvan voetpad (km)" = \(r) nl_num(up(r, "km_voetpad") + eem("km_voetpad")),
    "waarvan fietspad (km)" = \(r) nl_num(up(r, "km_fietspad") + eem("km_fietspad")),
    "waarvan onverhard pad (km)" = \(r) nl_num(up(r, "km_onverhard") + eem("km_onverhard")),
    "waarvan verharde weg (km)" = \(r) nl_num(up(r, "km_weg") + eem("km_weg")),
    "waarvan over Klompenpad of streekpad (km)" = \(r) nl_num(up(r, "km_wandelroute") + eem("km_wandelroute")),
    "Maaiveld bij de start (m NAP)" = \(r) nl_num(mean(head(prof_tbl$maaiveld_m_nap[prof_tbl$route == r & prof_tbl$profiel == prof], 10))),
    "Tot Amersfoort binnen 150 m van het water" = \(r) sprintf("%d%%", as.integer(up(r, "pct_binnen_150m_water")))
  )
  c(
    sprintf("## In het kort: %s\n", cfg$profiles[[prof]]$name),
    str_c("| | ", str_c(map_chr(codes, desc_name), collapse = " | "), " |"),
    str_c("|---|", strrep("---|", length(codes))),
    imap_chr(rows, \(f, lab) str_c("| ", lab, " | ", str_c(map_chr(codes, f), collapse = " | "), " |")),
    ""
  )
}

#' Step 09: write the route document
#'
#' @param cfg Settings from [eem_config()].
#' @param date Date printed in the document.
#' @return Path of the Markdown file, invisibly.
step_document <- function(cfg = eem_config(), date = Sys.Date()) {
  desc <- read_csv(file.path(cfg$data, "route_beschrijving.csv"), show_col_types = FALSE)
  vgl <- read_csv(file.path(cfg$out, "Eemwandeling_route_vergelijking.csv"), show_col_types = FALSE)
  checks <- read_csv(file.path(cfg$out, "Eemwandeling_controlepunten.csv"), show_col_types = FALSE)
  prof_tbl <- read_csv(file.path(cfg$out, "Eemwandeling_lengteprofielen.csv"), show_col_types = FALSE)
  rg <- file.path(cfg$work, "routes.gpkg")
  stops <- st_drop_geometry(read_layer(rg, "stopplaatsen_per_route"))
  routes <- st_drop_geometry(read_layer(rg, "routes"))
  wm <- read_csv(file.path(cfg$data, "water_en_mensen.csv"), show_col_types = FALSE)
  codes <- names(cfg$routes)

  md <- c(
    "# Eemwandeling: drie routeopties van beek naar Eemmeer\n",
    sprintf("*Werkversie %s. Routes berekend, nog niet verkend; laten controleren voor gebruik buiten het kernteam.*\n", format(date, "%d-%m-%Y")),
    "Per route zijn twee varianten berekend: **dicht bij het water** en **zo veel mogelijk onverhard** (mijdt verharde wegen en fietspaden waar dat kan). Beide lopen langs dezelfde stopplaatsen.\n",
    "**Eerste idee.** Alle routes en stops zijn een voorstel, nog zonder verhalen van bewoners, wijkkranten, de historische kring en mensen van het waterschap. Ik heb geen enkele stop bezocht. Of je er echt bij het water kunt komen, moet in het veld blijken. Elke stop is optioneel.\n"
  )
  for (prof in names(cfg$profiles)) {
    md <- c(md, summary_table(prof, cfg, desc, vgl, routes, prof_tbl))
  }
  md <- c(md, str_c(
    "De routes zijn berekend over het padennetwerk van OpenStreetMap, met voorkeur voor paden dicht bij het water ",
    "en voor gemarkeerde wandelroutes (Klompenpaden, streekpaden). Voetpad, fietspad, onverhard en weg zijn daarna elke 10 m ",
    "getoetst aan de BGT (Basisregistratie Grootschalige Topografie, de meest gedetailleerde kaart van Nederland). ",
    "Paden die niet als weg- of padvlak in de BGT staan (veld- en bospaden) tellen als onverhard; die stukken vooral in het veld controleren.\n"
  ))
  days <- filter(read_days(cfg, stops), profiel == "onverhard")
  md <- c(md, "## In drie dagen, ongeveer 40 km\n", "Per route een voorstel voor drie dagen met twee stops per dag (uitgaande van ongeveer 3,5 km per uur en 45 tot 60 minuten per stop; zo veel mogelijk onverhard, zonder zijsprongen). Overnachten, eten en openbaar vervoer zijn nog niet uitgezocht.\n")
  for (r in unique(days$route)) {
    x <- filter(days, route == r)
    st <- day_stops_text(x$stops, distinct(stops, id, naam))
    md <- c(
      md, sprintf("**Vanaf %s: %s km**\n", x$naam[1], nl_num(max(x$km_tot) - min(x$km_van))),
      sprintf("- Dag %d: %s tot %s, %s km%s", as.integer(x$dag), x$van_naam, x$tot_naam, nl_num(x$km), ifelse(nzchar(st), str_c(" (stops: ", st, ")"), "")), ""
    )
  }
  s_w <- filter(stops, profiel == "water")
  c_w <- filter(checks, profiel == "water")
  first <- codes[1]
  km_e01 <- \(r) s_w$km_langs_route[s_w$route == r & s_w$id == "E01"][1]

  for (r in c(codes, "E")) {
    b <- filter(desc, route == r)
    md <- c(md, sprintf("## %s\n", b$naam), sprintf("**Waarom deze route.** %s\n", b$sterk), sprintf("**Waarom niet.** %s\n", b$minder), "**Stopplaatsen**\n")
    ss <- s_w |>
      filter(route == if (r == "E") first else r, str_starts(id, r)) |>
      arrange(km_langs_route)
    for (i in seq_len(nrow(ss))) {
      s <- ss[i, ]
      extra <- if (s$afstand_tot_route_m > 200) sprintf(" (zijsprong \u00b1%.0f m)", round(s$afstand_tot_route_m, -2)) else ""
      goed <- if (filled(s$goed)) str_c(" *Wat helpt het water hier:* ", s$goed) else ""
      speelt <- if (filled(s$speelt)) str_c(" *Wat speelt hier:* ", s$speelt) else ""
      md <- c(md, sprintf("- **%s %s**%s. %s%s%s", s$id, s$naam, extra, s$verhaal, goed, speelt))
    }
    if (r != "E") {
      md <- c(md, "", "**Te controleren** (variant dicht bij het water; km langs de route)\n")
      cc <- c_w |>
        filter(route == r, !str_detect(omschrijving, "^E\\d"), km <= km_e01(r) + 0.5)
      md <- c(md, sprintf("- km %s: %s", nl_num(cc$km), cc$omschrijving)[seq_len(nrow(cc))])
    } else {
      md <- c(md, "", "**Te controleren langs de Eem** (km vanaf de Koppelpoort)\n")
      amf <- km_e01(first)
      cc <- filter(c_w, route == first, km > amf + 0.5)
      md <- c(md, sprintf("- km %s: %s", nl_num(cc$km - amf), cc$omschrijving)[seq_len(nrow(cc))])
      md <- c(md, "", "**Water en mensen langs de Eem**\n")
      md <- c(md, sprintf("- **%s** (%s). %s", wm$naam, wm$adres, wm$toelichting)[seq_len(nrow(wm))])
    }
    md <- c(md, "")
  }
  md <- c(
    md, "## Hoe gemaakt\n",
    str_c(
      "Alles is opnieuw te maken met de scripts in de repository eemwandeling (R en QGIS), zonder AI. ",
      "Data: BRT TOP10NL en AHN via PDOK (Kadaster, CC BY 4.0; AHN CC0). Teksten en bronnen per stop staan in ",
      "data/stopplaatsen.csv, de routebeschrijvingen in data/route_beschrijving.csv.\n"
    )
  )
  out <- file.path(cfg$out, "Eemwandeling_routeopties.md")
  writeBin(charToRaw(enc2utf8(str_c(md, collapse = "\n"))), out)
  message("-> ", out)
  pandoc <- Sys.which("pandoc")
  if (!nzchar(pandoc) && nzchar(Sys.getenv("RSTUDIO_PANDOC"))) pandoc <- file.path(Sys.getenv("RSTUDIO_PANDOC"), "pandoc")
  if (nzchar(pandoc)) {
    docx <- file.path(cfg$out, "Eemwandeling_routeopties.docx")
    system2(pandoc, c(shQuote(out), "-o", shQuote(docx)))
    message("-> ", docx)
  } else {
    message("pandoc niet gevonden: alleen Markdown gemaakt")
  }
  invisible(out)
}
