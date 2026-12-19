# Step 08: one self-contained HTML file with map, data, elevation image and
# Leaflet inside. It opens by double-clicking, also without internet (fonts
# fall back to the system font), and can be shared by e-mail, a USB stick or
# any web host.
#
# Inputs : web/index.html, web/data.json, web/top10.json,
#          web/lib/leaflet.{js,css}, web/lib/fonts/*.woff2,
#          web/rem_kaart.webp + web/rem_kaart.json (step 11),
#          web/peil.json (step 14, optional),
#          web/ahn_kaart.webp + web/ahn_kaart.json (step 15, optional),
#          web/wkp_reeksen.json (step 16, optional),
#          web/wkp_waterplanten.json (step 17, optional),
#          web/wkp_macrofauna.json (step 18, optional)
#          web/wkp_mspaf.json (step 19, optional)
# Output : output/Eemwandeling_kaart.html
#
# Uses only base R and {jsonlite}/{base64enc}, so the GitHub Action needs no
# spatial packages for this step.

#' Read a text file as one UTF-8 string
#'
#' @param path File.
#' @return Character scalar.
read_text <- function(path) {
  txt <- readChar(path, file.size(path), useBytes = TRUE)
  Encoding(txt) <- "UTF-8"
  txt
}

#' File as a base64 data URI
#'
#' @param path File.
#' @param mime MIME type.
#' @return Character scalar.
data_uri <- function(path, mime) {
  paste0("data:", mime, ";base64,", base64enc::base64encode(path))
}

#' Build the stand-alone HTML page
#'
#' The JSON files are embedded as they are (no re-encoding), so the numbers in
#' the page are exactly those of step 07.
#'
#' @param web Folder with index.html, the data files and lib/.
#' @return The HTML as a character scalar.
standalone_html <- function(web) {
  html <- read_text(file.path(web, "index.html"))
  css <- read_text(file.path(web, "lib", "leaflet.css"))
  js <- read_text(file.path(web, "lib", "leaflet.js"))
  html <- sub(
    '<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.css">',
    paste0("<style>", css, "</style>"), html,
    fixed = TRUE
  )
  html <- sub(
    '<script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js"></script>',
    paste0("<script>", gsub("</script>", "<\\/script>", js, fixed = TRUE), "</script>"), html,
    fixed = TRUE
  )
  parts <- c(
    data = read_text(file.path(web, "data.json")),
    top10 = read_text(file.path(web, "top10.json"))
  )
  # elevation relative to the water, optional layer (step 11)
  rem <- jsonlite::fromJSON(file.path(web, "rem_kaart.json"), simplifyVector = FALSE)
  rem$url <- data_uri(file.path(web, "rem_kaart.webp"), "image/webp")
  parts["rem"] <- jsonlite::toJSON(rem, auto_unbox = TRUE, digits = NA)
  # optional layer: water level areas with target levels (step 14)
  peil <- file.path(web, "peil.json")
  if (file.exists(peil)) parts["peil"] <- read_text(peil)
  # optional layer: AHN elevation map in AHN colours (step 15)
  ahn <- file.path(web, "ahn_kaart.json")
  if (file.exists(ahn)) {
    ahn_info <- jsonlite::fromJSON(ahn, simplifyVector = FALSE)
    ahn_info$url <- data_uri(file.path(web, "ahn_kaart.webp"), "image/webp")
    parts["ahn"] <- jsonlite::toJSON(ahn_info, auto_unbox = TRUE, digits = NA)
  }
  # optional layer: water quality time series per measuring point (step 16)
  wkp <- file.path(web, "wkp_reeksen.json")
  if (file.exists(wkp)) parts["wkp"] <- read_text(wkp)
  # water plants per measuring point for the same layer (step 17)
  flora <- file.path(web, "wkp_waterplanten.json")
  if (file.exists(flora)) parts["flora"] <- read_text(flora)
  # macrofauna per measuring point for the same layer (step 18)
  macro <- file.path(web, "wkp_macrofauna.json")
  if (file.exists(macro)) parts["macro"] <- read_text(macro)
  # toxic pressure of substance mixtures (step 19)
  mspaf <- file.path(web, "wkp_mspaf.json")
  if (file.exists(mspaf)) parts["mspaf"] <- read_text(mspaf)
  for (f in sort(list.files(file.path(web, "lib", "fonts"), pattern = "\\.woff2$", full.names = TRUE))) {
    html <- gsub(
      paste0("url(lib/fonts/", basename(f), ")"),
      paste0("url(", data_uri(f, "font/woff2"), ")"), html,
      fixed = TRUE
    )
  }
  payload <- paste0("{", paste0('"', names(parts), '":', parts, collapse = ","), "}")
  payload <- gsub("</", "<\\/", payload, fixed = TRUE)
  sub("<body>", paste0("<body>\n<script>window.EMBED=", payload, ";</script>"), html, fixed = TRUE)
}

#' Step 08: write output/Eemwandeling_kaart.html
#'
#' @param cfg Settings from [eem_config()] (only `web` and `out` are used).
#' @return Path of the HTML file, invisibly.
step_standalone <- function(cfg = eem_config()) {
  dir.create(cfg$out, recursive = TRUE, showWarnings = FALSE)
  out <- file.path(cfg$out, "Eemwandeling_kaart.html")
  # write the bytes as they are: independent of the locale of the R session
  writeBin(charToRaw(enc2utf8(standalone_html(cfg$web))), out)
  message(sprintf("-> %s (%.1f MB)", out, file.size(out) / 1e6))
  invisible(out)
}
