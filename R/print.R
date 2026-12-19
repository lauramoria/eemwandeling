# Step 13: maps to print -> output/print/
#   Eemwandeling_wandelkaart_<route>.pdf  A4 walking map: overview and sheets at 1:25.000
#   Eemwandeling_wandelkaart_<route>_drie_dagen.pdf
#                                         the same for the three-day route (data/dagindeling.csv)
#   Eemwandeling_A0_<background>.pdf      A0 poster of the whole area
#                                         (schrijfkaart: grey topographic map, to write on)
#   Eemwandeling_achtergronden.png        the same cut-out on every background, to choose from
#
# The sheets and the map to write on use the BRT background map (PDOK, needs internet the first time).
# The poster shows no roads and paths, only relief, water, place names, routes
# and stops; the map to write on has the grey BRT map below, the overview of the
# walking maps the plain BRT map in colour, as on the web map.

print_route_cols <- c(L = "#d62839", V = "#7b2cbf", H = "#0a9396")
print_stop_cols <- c(
  water_en_wijk = "#c77dff", beekherstel = "#2a9d8f", geschiedenis = "#b07a4a", waterdiertjes = "#5aa9e6",
  verhalen = "#e9a03b", ontmoeten = "#f4d35e", beek = "#9ec9f0", waterkwaliteit = "#9a9a9a"
)
print_note <- "Eerste idee: de route is berekend en nog niet verkend. Controleer paden, oversteken en openstelling in het veld."
print_sources <- paste0(
  "Bronnen: TOP10NL en BRT-achtergrondkaart © Kadaster (CC BY 4.0); AHN4 en BGT via PDOK (CC0); ",
  "paden © OpenStreetMap-bijdragers (ODbL)."
)


# Helpers --------------------------------------------------------------------------------

#' Looks of the print backgrounds
#'
#' @return Named list with per background the title, the colours for text
#'   (`ink`), halo, water and panel, and the legend text. `brt` is the level
#'   of the BRT tiles for a map without relief.
print_themes <- function() {
  light <- list(ink = "#3a3228", halo = "#fffdf6", water = "#1f6fb4", panel = "#fffdf6")
  dark <- list(ink = "#f1ead8", halo = "#0b0d1a", water = "#d4ecf3", panel = "#0b0d1a")
  rem_legend <- "hoogte ten opzichte van het waterpeil van de Eem en de beken (m)"
  list(
    ahn = c(light, title = "AHN: hoogte boven NAP", legend = "hoogte maaiveld (m NAP)"),
    rem = c(dark, title = "REM: hoogte ten opzichte van het water", legend = rem_legend),
    rem_ahn = c(light, title = "REM in de kleuren van de AHN", legend = rem_legend),
    patroon = c(dark, title = "Patroon: kleine hoogteverschillen", legend = "hoogte ten opzichte van de omgeving, straal 250 m (m)"),
    schrijfkaart = list(
      ink = "#3a3a3a", halo = "#ffffff", water = "#8fc1e3", panel = "#ffffff", water_text = "#2f78ad", brt = 9,
      title = "Schrijfkaart: topografische kaart in grijs"
    ),
    # the plain BRT map in colour, as below the web map
    kaart = list(
      ink = "#1b2329", halo = "#ffffff", water = "#a9d3f2", panel = "#ffffff", water_text = "#2f78ad", brt = 8,
      brt_layer = "standaard", title = "Topografische kaart (BRT)"
    )
  )
}

#' Register the map font (Cormorant Garamond, also used on the web map)
#'
#' @param cfg Settings from [eem_config()].
#' @return The font family name.
print_font <- function(cfg) {
  f <- file.path(cfg$web, "lib", "fonts", paste0("cormorant-garamond-latin-", c("600-normal", "500-italic", "600-italic"), ".woff2"))
  if (!"EemMap" %in% systemfonts::registry_fonts()$family) {
    systemfonts::register_font("EemMap", plain = f[1], bold = f[1], italic = f[2], bolditalic = f[3])
  }
  "EemMap"
}

#' Font size in points as `cex` of the open device
#'
#' @param pt Size in points.
#' @return Numeric.
pt_cex <- function(pt) pt / graphics::par("ps")

#' Numbers in Dutch notation
#'
#' @param x Numbers.
#' @param digits Decimals; `NULL` drops trailing zeros.
#' @return Character vector.
dutch <- function(x, digits = NULL) {
  out <- if (is.null(digits)) {
    format(x, trim = TRUE, drop0trailing = TRUE, decimal.mark = ",")
  } else {
    format(round(x, digits), nsmall = digits, trim = TRUE, decimal.mark = ",")
  }
  sub("^-", "−", out)
}

#' Background raster as colours
#'
#' @param name Background, see [print_themes()].
#' @param dtm,rem `SpatRaster` filled terrain and relative elevation, same grid.
#' @param bb Map window `c(xmin, ymin, xmax, ymax)` (RD).
#' @param res Cell size of the result (m).
#' @param water Colour of cells without terrain (open water).
#' @return A list with `img` (colour matrix), `cols`, `ticks` and `pos` for the legend.
print_background <- function(name, dtm, rem, bb, res, water = "#1f6fb4") {
  e <- terra::ext(bb[1], bb[3], bb[2], bb[4])
  fact <- max(1, round(res / terra::res(dtm)[1]))
  prep <- \(r) if (fact > 1) terra::aggregate(terra::crop(r, e), fact, mean, na.rm = TRUE) else terra::crop(r, e)
  z <- prep(dtm)
  n <- 256
  gamma <- 0.5
  range <- c(-4, 6)
  ticks <- c(-4, -2, 0, 2, 4, 6)
  if (name == "ahn") {
    v <- z
    range <- c(-4, 30)
    ticks <- c(-4, 0, 2, 5, 10, 20, 30)
    lim <- signed_stretch(range, gamma)
    m <- seq(lim[1], lim[2], length.out = n)
    m <- sign(m) * abs(m)^(1 / gamma)
    ch <- map(2:4, \(i) approx(relief_ramp$z, relief_ramp[[i]], xout = m, rule = 2)$y)
    cols <- grDevices::rgb(ch[[1]], ch[[2]], ch[[3]], maxColorValue = 255)
  } else if (name == "patroon") {
    # with a margin, so that the moving average also works at the edge of the map
    v <- prep(local_relief(terra::crop(dtm, terra::extend(e, 500)), radius = 250, coarse = 4))
    range <- c(-0.8, 0.8)
    gamma <- 1
    ticks <- c(-0.8, -0.4, 0, 0.4, 0.8)
    cols <- rem_palette(range, gamma, "patroon", n)
  } else {
    v <- prep(rem)
    cols <- rem_palette(range, gamma, if (name == "rem") "boven-onder" else "ahn", n)
  }
  lim <- signed_stretch(range, gamma)
  x <- signed_stretch(pmin(pmax(terra::values(v, mat = FALSE), range[1]), range[2]), gamma)
  idx <- pmin(n, pmax(1, 1 + floor((x - lim[1]) / diff(lim) * n)))
  # flat land keeps its colour; slopes get lighter or darker
  flat <- sin(40 * pi / 180)
  s <- terra::values(hillshade(z, exaggeration = 4), mat = FALSE)
  s[is.na(s)] <- flat
  k <- pmin(pmax(1 + 0.7 * (s - flat), 0.6), 1.15)
  rgb <- t(grDevices::col2rgb(cols))[idx, , drop = FALSE] * k
  gap <- is.na(x)
  rgb[gap, ] <- 0
  img <- grDevices::rgb(pmin(rgb, 255), maxColorValue = 255)
  img[gap] <- water
  img <- matrix(img, terra::nrow(v), terra::ncol(v), byrow = TRUE)
  list(img = img, cols = cols, ticks = ticks, pos = (signed_stretch(ticks, gamma) - lim[1]) / diff(lim))
}

#' Text with a halo
#'
#' @param x,y Position in map units.
#' @param label Text.
#' @param pt Font size in points.
#' @param col,halo Colours.
#' @param width Halo width as a share of the font size.
#' @param ... Passed to [graphics::text()].
#' @return Nothing.
halo_text <- function(x, y, label, pt, col, halo, width = 0.09, ...) {
  inch <- pt / 72 * width
  ux <- diff(graphics::grconvertX(c(0, inch), "inches", "user"))
  uy <- diff(graphics::grconvertY(c(0, inch), "inches", "user"))
  for (a in seq(0, 2 * pi, length.out = 13)[-13]) {
    graphics::text(x + cos(a) * ux, y + sin(a) * uy, label, col = halo, cex = pt_cex(pt), ...)
  }
  graphics::text(x, y, label, col = col, cex = pt_cex(pt), ...)
}

#' Choose labels that do not overlap
#'
#' Goes through the labels in the given order and keeps a label when its box
#' is free of the boxes kept so far and of `taken`.
#'
#' @param x,y Label centres.
#' @param w,h Label width and height (same units).
#' @param taken Matrix of boxes already in use (xmin, ymin, xmax, ymax).
#' @return Logical vector: which labels to draw.
free_labels <- function(x, y, w, h, taken = matrix(numeric(0), ncol = 4)) {
  keep <- logical(length(x))
  for (i in seq_along(x)) {
    b <- c(x[i] - w[i] / 2, y[i] - h[i] / 2, x[i] + w[i] / 2, y[i] + h[i] / 2)
    hit <- taken[, 1] < b[3] & taken[, 3] > b[1] & taken[, 2] < b[4] & taken[, 4] > b[2]
    if (!any(hit)) {
      keep[i] <- TRUE
      taken <- rbind(taken, b)
    }
  }
  keep
}

#' Write text along a line, letter by letter
#'
#' @param xy Coordinate matrix of the line.
#' @param label Text.
#' @param pt Font size in points.
#' @param col,halo Colours.
#' @param family Font family.
#' @param spacing Extra space between letters, as a share of the letter height.
#' @param offset Distance above the line, as a share of the letter height.
#' @return Matrix with the box of each letter (xmin, ymin, xmax, ymax); no rows
#'   when the text does not fit on the line.
text_along <- function(xy, label, pt, col, halo, family, spacing = 0.18, offset = 0.75) {
  if (xy[1, 1] > xy[nrow(xy), 1]) xy <- xy[nrow(xy):1, , drop = FALSE]
  ch <- strsplit(label, "")[[1]]
  em <- graphics::strheight("M", cex = pt_cex(pt), family = family, font = 3) * 1.4
  w <- graphics::strwidth(ch, cex = pt_cex(pt), family = family, font = 3) + em * spacing
  len <- c(0, cumsum(sqrt(rowSums(diff(xy)^2))))
  if (max(len) < sum(w) * 1.05) {
    return(matrix(numeric(0), ncol = 4))
  }
  # smooth the line so that the letters do not jump
  at <- seq(0, max(len), length.out = 200)
  px <- stats::smooth.spline(at, approx(len, xy[, 1], at, ties = "ordered")$y, spar = 0.75)$y
  py <- stats::smooth.spline(at, approx(len, xy[, 2], at, ties = "ordered")$y, spar = 0.75)$y
  s <- (max(len) - sum(w)) / 2 + cumsum(w) - w / 2
  d <- max(len) / 60
  on <- \(p, q) approx(at, p, q, rule = 2)$y
  ang <- atan2(on(py, s + d) - on(py, s - d), on(px, s + d) - on(px, s - d))
  gx <- on(px, s) - sin(ang) * em * offset
  gy <- on(py, s) + cos(ang) * em * offset
  deg <- ang * 180 / pi
  letters_at <- which(ch != " ")
  for (i in letters_at) halo_text(gx[i], gy[i], ch[i], pt, halo, halo, srt = deg[i], family = family, font = 3)
  for (i in letters_at) graphics::text(gx[i], gy[i], ch[i], col = col, cex = pt_cex(pt), srt = deg[i], family = family, font = 3)
  cbind(gx - em / 2, gy - em / 2, gx + em / 2, gy + em / 2)
}

#' Points at whole kilometres along a route
#'
#' @param line An sfc LINESTRING (RD).
#' @param step Distance between the points (km).
#' @return An sf of points with column `km`.
km_points <- function(line, step = 1) {
  km <- seq_len(floor(as.numeric(st_length(line)) / 1000 / step)) * step
  st_sf(km = km, geometry = st_line_interpolate(rep(line, length(km)), km * 1000))
}

#' Divide a route over map sheets
#'
#' Walks along the route and starts a new sheet when the next stretch no
#' longer fits. Sheets are centred on their stretch.
#'
#' @param line An sfc LINESTRING (RD).
#' @param width,height Sheet size in the field (m).
#' @param margin Free space between the route and the sheet edge (m).
#' @param overlap Length of route repeated on the next sheet (m).
#' @return A tibble with `sheet`, `km_from`, `km_to`, `xmin`, `ymin`, `xmax`, `ymax`.
route_sheets <- function(line, width, height, margin = 350, overlap = 300) {
  total <- as.numeric(st_length(line))
  d <- unique(c(seq(0, total, by = 25), total))
  xy <- st_coordinates(st_line_interpolate(rep(line, length(d)), d))[, 1:2]
  out <- list()
  i <- 1
  repeat {
    spread <- \(v) cummax(v[i:length(v)]) - cummin(v[i:length(v)])
    fits <- spread(xy[, 1]) <= width - 2 * margin & spread(xy[, 2]) <= height - 2 * margin
    j <- i + sum(cumprod(fits)) - 1
    cx <- mean(range(xy[i:j, 1]))
    cy <- mean(range(xy[i:j, 2]))
    out[[length(out) + 1]] <- tibble(
      sheet = length(out) + 1, km_from = d[i] / 1000, km_to = d[j] / 1000,
      xmin = cx - width / 2, ymin = cy - height / 2, xmax = cx + width / 2, ymax = cy + height / 2
    )
    if (j == length(d)) break
    i <- max(i + 1, j - round(overlap / 25))
  }
  bind_rows(out)
}

#' BRT background map for a window, from the PDOK tiles in RD
#'
#' @param cfg Settings from [eem_config()].
#' @param bb Window `c(xmin, ymin, xmax, ymax)` (RD).
#' @param level Tile level; 10 = 3.36 m per pixel.
#' @param layer BRT style.
#' @return A list with `img` (raster) and `bb` (window of the tiles).
brt_window <- function(cfg, bb, level = 10, layer = "standaard") {
  span <- 256 * 3440.64 / 2^level
  x0 <- -285401.92
  y0 <- 903401.92
  cols <- floor((bb[1] - x0) / span):floor((bb[3] - x0) / span)
  rows <- floor((y0 - bb[4]) / span):floor((y0 - bb[2]) / span)
  dir <- file.path(cfg$raw, "brt", layer)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  tile <- \(k, r) {
    f <- file.path(dir, sprintf("%d_%d_%d.png", level, k, r))
    if (!file.exists(f)) {
      sprintf("https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0/%s/EPSG:28992/%02d/%d/%d.png", layer, level, k, r) |>
        httr2::request() |>
        httr2::req_user_agent(cfg$user_agent) |>
        httr2::req_retry(max_tries = 4) |>
        httr2::req_perform(path = f)
    }
    magick::image_read(f)
  }
  strips <- map(rows, \(r) magick::image_append(do.call(c, map(cols, \(k) tile(k, r)))))
  list(
    img = grDevices::as.raster(magick::image_append(do.call(c, strips), stack = TRUE)),
    bb = c(x0 + min(cols) * span, y0 - (max(rows) + 1) * span, x0 + (max(cols) + 1) * span, y0 - min(rows) * span)
  )
}

#' BRT background map in pure grey
#'
#' Roads and buildings are a little darker than on the grey PDOK map and the
#' text is lighter, so that notes in ink stand out.
#'
#' @param cfg Settings from [eem_config()].
#' @param bb Map window (RD).
#' @param level Level of the tiles; higher has more detail and smaller text.
#' @return Like [brt_window()]: a list with `img` and `bb`.
brt_grey <- function(cfg, bb, level = 9) {
  brt <- brt_window(cfg, bb, level = level, layer = "grijs")
  grey <- grDevices::col2rgb(as.vector(brt$img)) / 255
  grey <- colSums(grey * c(0.3, 0.59, 0.11))^1.4
  brt$img <- structure(grDevices::grey(pmin(pmax(grey, 0.42), 1)), dim = dim(brt$img), class = "raster")
  brt
}

#' Read everything the print maps draw
#'
#' @param cfg Settings from [eem_config()].
#' @param profile Route profile to print.
#' @return A named list of layers in RD.
print_layers <- function(cfg, profile = "onverhard") {
  gp <- file.path(cfg$work, "lagen.gpkg")
  rg <- file.path(cfg$work, "routes.gpkg")
  web <- jsonlite::fromJSON(file.path(cfg$web, "data.json"), simplifyVector = FALSE)
  brooks <- map(web$beeklabels, \(b) {
    xy <- do.call(rbind, map(b[[2]], \(p) c(p[[2]], p[[1]])))
    line <- st_transform(st_sfc(st_linestring(xy), crs = 4326), cfg$crs)
    list(naam = b[[1]], xy = st_coordinates(line)[, 1:2])
  })
  rank <- c(woonkern = 1, deelkern = 2, buurtschap = 3)
  routes <- read_layer(rg, "routes")
  list(
    routes = routes |> filter(profiel == profile),
    stops = read_layer(rg, "stopplaatsen_per_route") |> filter(profiel == profile),
    days = read_days(cfg, read_layer(rg, "stopplaatsen_per_route"), routes) |> filter(profiel == profile),
    land = read_csv(file.path(cfg$data, "landschapsnamen.csv"), show_col_types = FALSE) |>
      st_as_sf(coords = c("lon", "lat"), crs = 4326) |>
      st_transform(cfg$crs),
    brooks = brooks,
    lakes = read_layer(gp, "water") |> filter(as.numeric(st_area(geometry)) >= 5e4),
    kern_l = read_layer(gp, "eem_systeem_lijn"),
    kern_v = read_layer(gp, "eem_systeem_vlak"),
    names = read_layer(gp, "namen") |>
      filter(type %in% names(rank)) |>
      mutate(rank = unname(rank[type])) |>
      arrange(rank)
  )
}


# Map parts ------------------------------------------------------------------------------

#' Legend bar of the background
#'
#' @param bg Result of [print_background()].
#' @param x0,x1,y0,y1 Position of the bar in user units.
#' @param pt Font size of the tick labels.
#' @param col Text colour.
#' @return Nothing.
print_legend_bar <- function(bg, x0, x1, y0, y1, pt, col) {
  xb <- seq(x0, x1, length.out = length(bg$cols) + 1)
  graphics::rect(xb[-length(xb)], y0, xb[-1] + (x1 - x0) / 500, y1, col = bg$cols, border = NA)
  graphics::text(x0 + bg$pos * (x1 - x0), y0 - (y1 - y0) * 0.9, dutch(bg$ticks), col = col, cex = pt_cex(pt))
}

#' Scale bar
#'
#' @param x,y Lower left corner in user units (m).
#' @param km Length in km.
#' @param parts Number of blocks.
#' @param h Height of the bar (m).
#' @param pt Font size.
#' @param col,bg Colours.
#' @return Nothing.
scale_bar <- function(x, y, km, parts, h, pt, col, bg = "white") {
  at <- x + (0:parts) * km * 1000 / parts
  graphics::rect(at[-length(at)], y, at[-1], y + h, col = rep_len(c(col, bg), parts), border = col)
  lab <- dutch(seq(0, km, length.out = parts + 1))
  lab[length(lab)] <- paste(lab[length(lab)], "km")
  graphics::text(at, y + h * 2.1, lab, col = col, cex = pt_cex(pt))
}

#' Stops as circles with their id
#'
#' @param xy Coordinate matrix.
#' @param id,category Stop id and category.
#' @param r Radius (m).
#' @param pt Font size.
#' @return Nothing.
draw_stops <- function(xy, id, category, r, pt) {
  if (nrow(xy) == 0) {
    return(invisible())
  }
  cols <- coalesce(unname(print_stop_cols[category]), "#cccccc")
  graphics::symbols(xy[, 1], xy[, 2], circles = rep(r, nrow(xy)), inches = FALSE, add = TRUE, bg = cols, fg = "#1b2329", lwd = pt / 7)
  graphics::text(xy[, 1], xy[, 2], id, cex = pt_cex(pt), col = "#1b2329", font = 2)
}

#' Cover everything on the page outside the map with paper
#'
#' @param page,map Windows `c(xmin, ymin, xmax, ymax)`.
#' @return Nothing.
mask_outside <- function(page, map) {
  graphics::rect(
    c(page[1], map[3], page[1], page[1]), c(page[2], page[2], map[4], page[2]),
    c(map[1], page[3], page[3], page[3]), c(page[4], page[4], page[4], map[2]),
    col = "white", border = NA
  )
}

#' Draw the map without roads: relief, water, names, routes and stops
#'
#' Used for the poster, the comparison and the overview of the walking map.
#'
#' @param lay Layers from [print_layers()].
#' @param bg Result of [print_background()] or [brt_grey()].
#' @param th Theme, one of [print_themes()].
#' @param bb Map window (RD).
#' @param family Font for names.
#' @param k Size factor; 1 = A0.
#' @param codes Route codes to draw; the last one lies on top.
#' @param keep_free Matrix of boxes without labels.
#' @param name_rank Highest rank of place names to draw.
#' @return Nothing; draws on the open plot.
draw_relief_map <- function(lay, bg, th, bb, family, k = 1, codes = c("L", "H", "V"),
                            keep_free = matrix(numeric(0), ncol = 4), name_rank = 2) {
  ib <- bg$bb %||% bb
  graphics::rasterImage(bg$img, ib[1], ib[2], ib[3], ib[4], interpolate = TRUE)
  light <- !is.null(th$brt)
  # on the relief maps open water already has a colour
  if (light) graphics::plot(st_geometry(lay$lakes), add = TRUE, col = th$water, border = NA)
  graphics::plot(st_geometry(lay$kern_l), add = TRUE, col = th$water, lwd = 5 * k)
  graphics::plot(st_geometry(lay$kern_v), add = TRUE, col = th$water, border = th$water, lwd = 2 * k)
  inside <- \(xy) xy[, 1] > bb[1] & xy[, 1] < bb[3] & xy[, 2] > bb[2] & xy[, 2] < bb[4]
  lxy <- st_coordinates(lay$land)
  for (i in which(inside(lxy))) {
    pt <- (if (lay$land$grootte[i] == "groot") 60 else 40) * k
    txt <- paste(strsplit(toupper(lay$land$naam[i]), "")[[1]], collapse = " ")
    # shift names that would run off the map
    half <- graphics::strwidth(txt, cex = pt_cex(pt), family = family, font = 3) / 2 * 1.08
    x <- min(max(lxy[i, 1], bb[1] + half), bb[3] - half)
    # the high grounds have the darkest colours of the map, so their names are lighter
    on_dark <- !light && lay$land$ligging[i] == "hoog"
    ink <- if (on_dark) "#fffdf6" else grDevices::adjustcolor(th$ink, if (light) 0.35 else 0.7)
    halo_text(x, lxy[i, 2], txt, pt, ink, grDevices::adjustcolor(if (on_dark) "#0b0d1a" else th$halo, 0.1), width = 0.05, family = family, font = 3)
  }
  for (code in codes) {
    g <- st_geometry(lay$routes[lay$routes$route == code, ])
    graphics::plot(g, add = TRUE, col = "white", lwd = 17 * k)
    graphics::plot(g, add = TRUE, col = print_route_cols[[code]], lwd = 10 * k)
  }
  letters_box <- map(lay$brooks, \(b) {
    text_along(b$xy, b$naam, (if (b$naam == "Eem") 46 else 27) * k, th$water_text %||% th$water, th$halo, family)
  })
  # place names that fit between the stops
  stops <- lay$stops |>
    filter(route %in% codes) |>
    distinct(id, .keep_all = TRUE)
  sxy <- st_coordinates(stops)
  r <- diff(graphics::grconvertX(c(0, 5.6 * k / 25.4), "inches", "user"))
  nm <- lay$names |> filter(rank <= name_rank)
  nxy <- st_coordinates(nm)
  ok <- inside(nxy)
  nm <- nm[ok, ]
  nxy <- nxy[ok, , drop = FALSE]
  pt <- c(30, 22, 18)[nm$rank] * k
  w <- map2_dbl(nm$naam, pt, \(s, p) graphics::strwidth(s, cex = pt_cex(p), family = family)) * 1.15
  h <- map_dbl(pt, \(p) graphics::strheight("Mg", cex = pt_cex(p), family = family)) * 1.8
  taken <- rbind(cbind(sxy[, 1] - r, sxy[, 2] - r, sxy[, 1] + r, sxy[, 2] + r), keep_free, do.call(rbind, letters_box))
  for (i in which(free_labels(nxy[, 1], nxy[, 2], w, h, taken))) {
    halo_text(nxy[i, 1], nxy[i, 2], nm$naam[i], pt[i], th$ink, th$halo, family = family)
  }
  draw_stops(sxy, stops$id, stops$categorie, r, 15 * k)
}

#' Length of a three-day route and of its days, as text
#'
#' @param d Rows of one route from [read_days()].
#' @return Text such as `"37,7 km in drie dagen: 10,1 + 13,9 + 13,7 km"`.
days_text <- function(d) {
  sprintf("%s km in drie dagen: %s km", dutch(max(d$km_tot) - min(d$km_van), 1), paste(dutch(d$km, 1), collapse = " + "))
}

#' Labels on the map at the starts of the three-day routes
#'
#' @param lay Layers from [print_layers()].
#' @param codes Route codes to label.
#' @param k Size factor; 1 = A0.
#' @return Nothing.
draw_short_starts <- function(lay, codes, k = 1) {
  mm <- diff(graphics::grconvertX(c(0, 1 / 25.4), "inches", "user")) * k
  for (code in intersect(codes, lay$days$route)) {
    d <- lay$days[lay$days$route == code, ]
    xy <- c(d$van_x[1], d$van_y[1])
    lab <- sprintf("Drie dagen: %s km", dutch(max(d$km_tot) - min(d$km_van), 1))
    w <- graphics::strwidth(lab, cex = pt_cex(19 * k), font = 2) / 2 + 3 * mm
    y <- xy[2] - 15 * mm
    graphics::segments(xy[1], xy[2] - 5.6 * mm, xy[1], y, col = print_route_cols[[code]], lwd = 6 * k)
    graphics::rect(xy[1] - w, y - 5 * mm, xy[1] + w, y + 5 * mm, col = "#fffdf6", border = print_route_cols[[code]], lwd = 6 * k)
    graphics::text(xy[1], y, lab, cex = pt_cex(19 * k), font = 2, col = "#1b2329")
  }
}

#' Open a page: a ragg device with a plot window in metres
#'
#' @param file PNG file.
#' @param mm Page size `c(width, height)` in mm.
#' @param dpi Resolution.
#' @param bb Window that fills the page.
#' @return Nothing.
open_page <- function(file, mm, dpi, bb) {
  ragg::agg_png(file, width = mm[1], height = mm[2], units = "mm", res = dpi, background = "white")
  graphics::par(mar = c(0, 0, 0, 0), xaxs = "i", yaxs = "i")
  graphics::plot.new()
  graphics::plot.window(c(bb[1], bb[3]), c(bb[2], bb[4]))
}

#' Combine page images into one PDF
#'
#' @param png Page images in order.
#' @param file PDF file.
#' @param dpi Resolution of the pages.
#' @param quality JPEG quality.
#' @return `file`, invisibly.
pages_to_pdf <- function(png, file, dpi, quality = 88) {
  img <- do.call(c, map(png, magick::image_read))
  magick::image_write(img, file, format = "pdf", density = dpi, quality = quality, compression = "JPEG")
  invisible(file)
}


# Products -------------------------------------------------------------------------------

#' A0 poster
#'
#' @param cfg Settings from [eem_config()].
#' @param lay Layers from [print_layers()].
#' @param dtm,rem Terrain and relative elevation.
#' @param background Background, see [print_themes()].
#' @param dpi Resolution; lower for a proof.
#' @param pdf Write a PDF? If not, the page image is returned.
#' @return Path of the file.
print_poster <- function(cfg, lay, dtm, rem, background = "rem", dpi = 200, pdf = TRUE) {
  th <- print_themes()[[background]]
  fam <- print_font(cfg)
  mm <- c(1189, 841)
  u <- 33 # metres in the field per mm on paper (1:33.000)
  bb <- c(144200, 449900, 144200 + mm[1] * u, 449900 + mm[2] * u)
  bg <- if (is.null(th$brt)) {
    print_background(background, dtm, rem, bb, res = max(5, u * 25.4 / dpi), water = th$water)
  } else {
    brt_grey(cfg, bb, th$brt)
  }
  png <- file.path(tempdir(), paste0("poster_", background, ".png"))
  open_page(png, mm, dpi, bb)
  panel <- c(bb[3] - 462 * u, bb[4] - 318 * u, bb[3] - 18 * u, bb[4] - 18 * u)
  # the map to write on has an empty box for notes, in the corner without routes
  notes <- if (!is.null(th$brt)) c(bb[3] - 348 * u, bb[2] + 18 * u, bb[3] - 18 * u, bb[2] + 168 * u)
  draw_relief_map(lay, bg, th, bb, fam, keep_free = rbind(panel, notes))
  if (!is.null(notes)) {
    graphics::rect(notes[1], notes[2], notes[3], notes[4], col = "white", border = "#9a9a9a", lwd = 3)
    graphics::text(notes[1] + 8 * u, notes[4] - 11 * u, "Aantekeningen", adj = 0, family = fam, cex = pt_cex(34), col = th$ink)
  }

  draw_short_starts(lay, names(print_route_cols))
  px <- \(x) panel[1] + x * u
  py <- \(y) panel[4] - y * u
  graphics::rect(panel[1], panel[2], panel[3], panel[4], col = grDevices::adjustcolor(th$panel, if (is.null(th$brt)) 0.88 else 1), border = NA)
  graphics::text(px(16), py(26), "De Eemwandeling", adj = 0, family = fam, cex = pt_cex(108), col = th$ink)
  graphics::text(px(17), py(54), "Drie routes van de bronbeken in de Gelderse Vallei naar het Eemmeer", adj = 0, family = fam, font = 3, cex = pt_cex(38), col = th$ink)
  label <- c(L = "Lunterse Beek, start Lunteren", V = "Valkse Beek, start Wekerom", H = "Grift en Heiligenbergerbeek, start Veenendaal")
  for (i in seq_along(label)) {
    code <- names(label)[i]
    y <- py(62 + i * 13)
    graphics::segments(px(17), y, px(45), y, col = "white", lwd = 17)
    graphics::segments(px(17), y, px(45), y, col = print_route_cols[[code]], lwd = 10)
    km <- lay$routes$km[lay$routes$route == code]
    graphics::text(px(51), y, sprintf("%s (%s km)", label[[i]], dutch(km, 1)), adj = 0, cex = pt_cex(24), col = th$ink)
  }
  # three-day routes, next to the routes
  graphics::text(px(290), py(73), "In drie dagen, ongeveer 40 km (voorstel)", adj = 0, font = 2, cex = pt_cex(18), col = th$ink)
  for (i in seq_along(unique(lay$days$route))) {
    code <- unique(lay$days$route)[i]
    d <- lay$days[lay$days$route == code, ]
    short <- sprintf("Vanaf %s: %s km (%s)", d$naam[1], dutch(max(d$km_tot) - min(d$km_van), 1), paste(dutch(d$km, 1), collapse = " + "))
    graphics::text(px(290), py(73 + i * 11), short, adj = 0, cex = pt_cex(18), col = th$ink)
  }
  # the stops in two columns
  s <- lay$stops |>
    st_drop_geometry() |>
    distinct(id, .keep_all = TRUE) |>
    arrange(match(substr(id, 1, 1), c("L", "V", "H", "E")), id)
  half <- ceiling(nrow(s) / 2)
  for (i in seq_len(nrow(s))) {
    x <- 22 + (i - 1) %/% half * 218
    y <- 118 + (i - 1) %% half * 11.2
    draw_stops(cbind(px(x), py(y)), s$id[i], s$categorie[i], 4.7 * u, 11)
    graphics::text(px(x + 8), py(y), s$naam[i], adj = 0, cex = pt_cex(17.5), col = th$ink)
  }
  y <- 118 + half * 11.2 + 4
  if (!is.null(bg$cols)) {
    graphics::text(px(17), py(y), th$legend, adj = 0, cex = pt_cex(16), col = th$ink)
    print_legend_bar(bg, px(17), px(210), py(y + 13), py(y + 6), 15, th$ink)
  }
  scale_bar(px(if (is.null(bg$cols)) 17 else 245), py(y + 13), 5, 5, 2.6 * u, 15, th$ink, th$panel)
  graphics::text(px(17), py(y + 23), paste0("Langs de Eem lopen de drie routes samen. ", print_note, "\n", print_sources), adj = c(0, 1), cex = pt_cex(11.5), col = th$ink)
  grDevices::dev.off()
  if (!pdf) {
    return(png)
  }
  pages_to_pdf(png, file.path(cfg$out, "print", sprintf("Eemwandeling_A0_%s.pdf", background)), dpi)
}

#' The same cut-out on several backgrounds, side by side
#'
#' @param cfg,lay,dtm,rem See [print_poster()].
#' @param backgrounds Backgrounds to compare.
#' @param bb Cut-out (RD).
#' @return Path of the PNG.
print_comparison <- function(cfg, lay, dtm, rem, backgrounds = c("ahn", "rem", "rem_ahn", "patroon"),
                             bb = c(147000, 450500, 179000, 477500)) {
  fam <- print_font(cfg)
  mm <- c(190, 190 * (bb[4] - bb[2]) / (bb[3] - bb[1]))
  parts <- map_chr(backgrounds, \(b) {
    th <- print_themes()[[b]]
    bg <- print_background(b, dtm, rem, bb, res = 20, water = th$water)
    f <- file.path(tempdir(), paste0("vergelijk_", b, ".png"))
    open_page(f, mm, 220, bb)
    top <- c(bb[3] - 14500, bb[4] - 2700, bb[3], bb[4])
    draw_relief_map(lay, bg, th, bb, fam, k = 0.3, keep_free = rbind(top), name_rank = 1)
    graphics::rect(top[1], top[2], top[3], top[4], col = grDevices::adjustcolor(th$panel, 0.85), border = NA)
    graphics::text(top[1] + 500, top[4] - 800, th$title, adj = 0, cex = pt_cex(10.5), font = 2, col = th$ink)
    print_legend_bar(bg, top[1] + 600, top[3] - 700, top[4] - 1850, top[4] - 1450, 7, th$ink)
    grDevices::dev.off()
    f
  })
  img <- map(parts, \(f) magick::image_border(magick::image_read(f), "white", "8x8"))
  rows <- map(split(img, (seq_along(img) - 1) %/% 2), \(x) magick::image_append(do.call(c, unname(x))))
  out <- file.path(cfg$out, "print", "Eemwandeling_achtergronden.png")
  magick::image_write(magick::image_append(do.call(c, unname(rows)), stack = TRUE), out)
  out
}

#' Walking map on A4: an overview and sheets at 1:25.000
#'
#' @param cfg,lay,dtm,rem,background See [print_poster()]; `"kaart"` puts the
#'   plain BRT map below the overview, as on the web map.
#' @param code Route code.
#' @param dpi Resolution.
#' @param three_days `TRUE` for only the three-day route of [read_days()]:
#'   from its start to the Eemmeer, with km from that start and the days.
#' @return Path of the PDF.
print_walking_map <- function(cfg, lay, dtm, rem, code = "V", background = "kaart", dpi = 250, three_days = FALSE) {
  edge <- 8 # mm: most printers do not reach the edge of the paper
  foot <- 40 # mm below the map
  map_mm <- c(210 - 2 * edge, 297 - 2 * edge - foot)
  line <- st_geometry(lay$routes[lay$routes$route == code, ])
  days <- lay$days |> filter(route == code)
  stops <- lay$stops |> filter(route == code) |> arrange(km_langs_route)
  profile <- read_csv(file.path(cfg$out, "Eemwandeling_lengteprofielen.csv"), show_col_types = FALSE) |>
    filter(route == code, profiel == lay$routes$profiel[1])
  name <- str_remove(lay$routes$naam[lay$routes$route == code], "^Route ")
  file <- sprintf("Eemwandeling_wandelkaart_%s.pdf", cfg$gpx_names[[code]])
  if (three_days) {
    if (nrow(days) == 0) stop("No three-day route for route ", code, " in data/dagindeling.csv.")
    k0 <- days$km_van[1]
    line <- line_from(line, k0)
    stops <- stops |>
      filter(km_langs_route >= k0 - 0.05) |>
      mutate(km_langs_route = pmax(round(km_langs_route - k0, 1), 0))
    profile <- profile |>
      filter(km >= k0) |>
      mutate(km = km - k0)
    days <- days |> mutate(km_van = km_van - k0, km_tot = km_tot - k0)
    name <- sprintf("%s, in drie dagen vanaf %s", str_remove(name, " \\(start .*\\)$"), days$naam[1])
    file <- sprintf("Eemwandeling_wandelkaart_%s_drie_dagen.pdf", cfg$gpx_names[[code]])
  }
  w <- list(
    cfg = cfg, font = print_font(cfg), page = c(210, 297), edge = edge, foot = foot, dpi = dpi, code = code,
    line = line, col = print_route_cols[[code]], km = km_points(line),
    stops = stops, days = days, three_days = three_days, profile = profile,
    sheets = route_sheets(line, map_mm[1] * 25, map_mm[2] * 25),
    name = name
  )
  pages <- file.path(tempdir(), sprintf("wandelkaart_%s_%02d.png", code, 0:nrow(w$sheets)))
  walking_overview(pages[1], w, lay, dtm, rem, background)
  for (i in seq_len(nrow(w$sheets))) walking_sheet(pages[i + 1], w, i, cfg)
  pages_to_pdf(pages, file.path(cfg$out, "print", file), dpi)
}

#' The part of a route from a distance along it to its end
#'
#' @param line An sfc LINESTRING (RD).
#' @param km Distance from the start of the line (km).
#' @return An sfc LINESTRING that starts `km` along `line`.
line_from <- function(line, km) {
  xy <- st_coordinates(line)[, c("X", "Y"), drop = FALSE]
  d <- c(0, cumsum(sqrt(rowSums(diff(xy)^2))))
  at <- min(max(km * 1000, 0), max(d))
  i <- min(findInterval(at, d), nrow(xy) - 1)
  t <- if (d[i + 1] > d[i]) (at - d[i]) / (d[i + 1] - d[i]) else 0
  p <- xy[i, ] + t * (xy[i + 1, ] - xy[i, ])
  st_sfc(st_linestring(rbind(p, xy[(i + 1):nrow(xy), , drop = FALSE])), crs = st_crs(line))
}

#' Day lines for the top of the overview of a walking map
#'
#' @param w Settings made by [print_walking_map()].
#' @return Character vector, one line of text each.
walking_day_lines <- function(w) {
  d <- w$days
  if (nrow(d) == 0) {
    return(character())
  }
  if (!isTRUE(w$three_days)) {
    return(sprintf("Ook in drie dagen, vanaf %s: %s km (%s km)", d$naam[1], dutch(max(d$km_tot) - min(d$km_van), 1), paste(dutch(d$km, 1), collapse = " + ")))
  }
  stops <- day_stops_text(d$stops %||% rep(NA_character_, nrow(d)), st_drop_geometry(w$stops))
  sprintf(
    "Dag %d: %s tot %s, %s km%s", as.integer(d$dag), d$van_naam, d$tot_naam, dutch(d$km, 1),
    ifelse(nzchar(stops), paste0(" (stops: ", stops, ")"), "")
  )
}

#' Labels at the start and at the end of each day of a three-day route
#'
#' @param w Settings made by [print_walking_map()].
#' @param u Metres per mm.
#' @param pt Font size.
#' @param keep Function that tells which of a matrix of points to draw.
#' @param bb Map window (RD); a label that would fall below it goes above
#'   its point.
#' @return Nothing.
draw_day_ends <- function(w, u, pt, keep = \(xy) seq_len(nrow(xy)), bb = NULL) {
  d <- w$days
  if (!isTRUE(w$three_days) || nrow(d) == 0) {
    return(invisible())
  }
  xy <- rbind(c(d$van_x[1], d$van_y[1]), cbind(d$tot_x, d$tot_y)[-nrow(d), , drop = FALSE])
  lab <- c("start", sprintf("einde dag %d", as.integer(d$dag[-nrow(d)])))
  for (j in keep(xy)) {
    graphics::points(xy[j, 1], xy[j, 2], pch = 22, cex = pt / 6, bg = "white", col = w$col, lwd = 2)
    dy <- 2.4 * pt / 6 * u
    if (!is.null(bb) && xy[j, 2] - 2 * dy < bb[2]) dy <- -dy
    halo_text(xy[j, 1], xy[j, 2] - dy, lab[j], pt, "#1b2329", "white", font = 2)
  }
}

#' First page of the walking map: the route and where the sheets lie
#'
#' @param file PNG file.
#' @param w Settings made by [print_walking_map()].
#' @param lay,dtm,rem,background See [print_poster()].
#' @return Nothing.
walking_overview <- function(file, w, lay, dtm, rem, background) {
  th <- print_themes()[[background]]
  days <- walking_day_lines(w)
  sh <- w$sheets
  b <- c(min(sh$xmin), min(sh$ymin), max(sh$xmax), max(sh$ymax)) + c(-300, -300, 300, 300)
  width <- w$page[1] - 2 * w$edge
  # leave room below the map for the list of stops and the height graph
  high <- w$page[2] - 117 - ceiling(nrow(w$stops) / 2) * 5.6
  u <- max((b[3] - b[1]) / width, (b[4] - b[2]) / high) # metres per mm
  mid <- c(b[1] + b[3], b[2] + b[4]) / 2
  half <- c(width, (b[4] - b[2]) / u) * u / 2
  b <- c(mid - half, mid + half)
  page <- c(b[1] - w$edge * u, b[4] + (34 - w$page[2]) * u, b[3] + w$edge * u, b[4] + 34 * u)
  open_page(file, w$page, w$dpi, page)
  bg <- if (is.null(th$brt)) {
    print_background(background, dtm, rem, b, res = 25, water = th$water)
  } else if (identical(th$brt_layer, "standaard")) {
    brt_window(w$cfg, b, level = th$brt, layer = "standaard")
  } else {
    brt_grey(w$cfg, b, th$brt)
  }
  route_lay <- lay
  route_lay$routes <- lay$routes[lay$routes$route == w$code, ]
  st_geometry(route_lay$routes) <- w$line
  # only the stops on the part of the route on this map
  route_lay$stops <- w$stops
  draw_relief_map(route_lay, bg, th, b, w$font, k = 0.3, codes = w$code, name_rank = 1)
  draw_day_ends(w, u, 8, bb = b)
  mask_outside(page, b)
  graphics::rect(sh$xmin, sh$ymin, sh$xmax, sh$ymax, border = "#1b2329", lwd = 1.2)
  halo_text(sh$xmin + 4 * u, sh$ymin + 4 * u, sh$sheet, 13, "#1b2329", "white", font = 2)
  x <- b[1]
  top <- if (length(days) > 1) 11 else 14
  graphics::text(x, page[4] - top * u, "De Eemwandeling", adj = 0, family = w$font, cex = pt_cex(30), col = "#1b2329")
  total <- as.numeric(st_length(w$line)) / 1000
  sub <- if (length(days) > 1) 20.5 else 26
  # text that would run off the page is made smaller
  fit <- \(txt, pt) pt_cex(pt) * min(1, (b[3] - x) / graphics::strwidth(txt, cex = pt_cex(pt)))
  title <- sprintf("%s: wandelkaart, %s km, zo veel mogelijk onverhard", w$name, dutch(total, 1))
  graphics::text(x, page[4] - sub * u, title, adj = 0, cex = fit(title, 11), col = "#1b2329")
  for (j in seq_along(days)) {
    graphics::text(x, page[4] - (sub + 1 + 3.6 * j) * u, days[j], adj = 0, cex = fit(days[j], 8.5), col = "#1b2329")
  }
  y <- b[2] - 7 * u
  graphics::text(x, y, sprintf("De kaders zijn de kaartbladen 1 tot en met %d, schaal 1:25.000 bij printen op 100%%.", nrow(sh)), adj = 0, cex = pt_cex(9.5))
  if (!is.null(bg$cols)) {
    print_legend_bar(bg, x, x + 80 * u, y - 10 * u, y - 6 * u, 7.5, "#1b2329")
    graphics::text(x + 84 * u, y - 8 * u, th$legend, adj = 0, cex = pt_cex(7.5))
  } else {
    graphics::text(x, y - 8 * u, "Achtergrond: BRT-achtergrondkaart (Kadaster), dezelfde kaart als op de webkaart.", adj = 0, cex = pt_cex(7.5))
  }
  stop_list(st_drop_geometry(w$stops), x, y - 22 * u, u, rows = ceiling(nrow(w$stops) / 2))
  # the height graph goes in the space that is left
  low <- page[2] + 26 * u
  free <- (y - (22 + ceiling(nrow(w$stops) / 2) * 5.6) * u - low) / u - 8
  if (free >= 15) profile_graph(w$profile, x + 10 * u, low, width - 12, min(free, 38), u, w$col)
  page_note(x, page[2] + 12 * u)
  grDevices::dev.off()
}

#' List of stops below a map, in two columns
#'
#' @param s Data frame with `id`, `categorie`, `naam`, `km_langs_route`.
#' @param x,y Upper left corner.
#' @param u Metres per mm.
#' @param rows Rows per column.
#' @return Nothing.
stop_list <- function(s, x, y, u, rows) {
  for (i in seq_len(nrow(s))) {
    sx <- x + (3 + (i - 1) %/% rows * 98) * u
    sy <- y - (i - 1) %% rows * 5.6 * u
    draw_stops(cbind(sx, sy), s$id[i], s$categorie[i], 2.4 * u, 5.4)
    graphics::text(sx + 4.4 * u, sy, sprintf("%s (km %s)", s$naam[i], dutch(s$km_langs_route[i], 1)), adj = 0, cex = pt_cex(8))
  }
}

#' Height of the land along the route
#'
#' @param p Data frame with `km` and `maaiveld_m_nap`.
#' @param x,y Lower left corner of the graph.
#' @param width,height Size in mm.
#' @param u Metres per mm.
#' @param col Colour of the route.
#' @return Nothing.
profile_graph <- function(p, x, y, width, height, u, col) {
  top <- ceiling(max(p$maaiveld_m_nap) / 5) * 5
  low <- min(0, floor(min(p$maaiveld_m_nap)))
  px <- \(km) x + km / max(p$km) * width * u
  py <- \(z) y + (z - low) / (top - low) * height * u
  for (z in seq(0, top, by = 5)) {
    graphics::segments(px(0), py(z), px(max(p$km)), py(z), col = if (z == 0) "#1b232980" else "#1b232930")
    graphics::text(px(0) - 2 * u, py(z), if (z == 0) "NAP" else z, adj = 1, cex = pt_cex(7))
  }
  graphics::polygon(c(px(p$km), px(max(p$km)), px(0)), c(py(p$maaiveld_m_nap), py(low), py(low)), col = grDevices::adjustcolor(col, 0.2), border = NA)
  graphics::lines(px(p$km), py(p$maaiveld_m_nap), col = col, lwd = 2.5)
  km <- seq(0, max(p$km), by = 5)
  graphics::text(px(km), y - 3.5 * u, km, cex = pt_cex(7))
  graphics::text(px(0), y + (height + 4) * u, "Hoogte langs de route (m NAP), afstand in km", adj = 0, cex = pt_cex(8.5))
}

#' Caveat and sources at the bottom of a page
#'
#' @param x,y Position (left, middle).
#' @return Nothing.
page_note <- function(x, y) {
  graphics::text(x, y, paste0(print_note, "\n", print_sources), adj = c(0, 0.5), cex = pt_cex(6), col = "#555555")
}

#' One sheet of the walking map at 1:25.000 on the BRT map
#'
#' @param file PNG file.
#' @param w Settings made by [print_walking_map()].
#' @param i Sheet number.
#' @param cfg Settings from [eem_config()].
#' @return Nothing.
walking_sheet <- function(file, w, i, cfg) {
  u <- 25
  q <- w$sheets[i, ]
  n <- nrow(w$sheets)
  b <- c(q$xmin, q$ymin, q$xmax, q$ymax)
  page <- c(b[1] - w$edge * u, b[2] - (w$edge + w$foot) * u, b[3] + w$edge * u, b[4] + w$edge * u)
  open_page(file, w$page, w$dpi, page)
  brt <- brt_window(cfg, b)
  graphics::rasterImage(brt$img, brt$bb[1], brt$bb[2], brt$bb[3], brt$bb[4], interpolate = TRUE)
  # 1 km grid of the RD coordinates
  graphics::abline(
    v = seq(ceiling(b[1] / 1000), floor(b[3] / 1000)) * 1000,
    h = seq(ceiling(b[2] / 1000), floor(b[4] / 1000)) * 1000, col = "#1b232930", lwd = 0.7
  )
  graphics::plot(w$line, add = TRUE, col = "#ffffffcc", lwd = 6.5)
  graphics::plot(w$line, add = TRUE, col = grDevices::adjustcolor(w$col, 0.75), lwd = 3.6)
  on_sheet <- \(xy) which(xy[, 1] > b[1] + 75 & xy[, 1] < b[3] - 75 & xy[, 2] > b[2] + 75 & xy[, 2] < b[4] - 75)
  kxy <- st_coordinates(w$km)
  j <- on_sheet(kxy)
  if (length(j) > 0) {
    graphics::symbols(kxy[j, 1], kxy[j, 2], circles = rep(2.1 * u, length(j)), inches = FALSE, add = TRUE, bg = "white", fg = w$col, lwd = 1.6)
    graphics::text(kxy[j, 1], kxy[j, 2], w$km$km[j], cex = pt_cex(6.8), font = 2, col = "#1b2329")
  }
  sxy <- st_coordinates(w$stops)
  j <- on_sheet(sxy)
  draw_stops(sxy[j, , drop = FALSE], w$stops$id[j], w$stops$categorie[j], 3 * u, 6.8)
  draw_day_ends(w, u, 7.5, on_sheet, bb = b)
  ends <- st_coordinates(st_line_interpolate(rep(w$line, 2), c(q$km_from, q$km_to) * 1000))
  if (i > 1) halo_text(ends[1, 1], ends[1, 2] + 5 * u, paste("van blad", i - 1), 8, "#1b2329", "white", font = 2)
  if (i < n) halo_text(ends[2, 1], ends[2, 2] + 5 * u, paste("naar blad", i + 1), 8, "#1b2329", "white", font = 2)
  mask_outside(page, b)
  graphics::rect(b[1], b[2], b[3], b[4], border = "#1b2329", lwd = 1)

  f <- \(mm) b[2] - mm * u
  graphics::text(b[1], f(6), sprintf("Blad %d van %d", i, n), adj = 0, family = w$font, cex = pt_cex(17), col = "#1b2329")
  title <- sprintf("%s, km %s tot %s", w$name, dutch(q$km_from, 1), dutch(q$km_to, 1))
  # smaller when a long name would reach the scale bar
  room <- b[3] - b[1] - (44 + 52) * u
  size <- pt_cex(10) * min(1, room / graphics::strwidth(title, cex = pt_cex(10)))
  graphics::text(b[1] + 44 * u, f(6), title, adj = 0, cex = size, col = "#1b2329")
  scale_bar(b[3] - 46 * u, f(8), 1, 4, 1.6 * u, 6.8, "#1b2329")
  graphics::text(b[3] - 26 * u, f(11), "1:25.000 bij printen op 100% · noord is boven", cex = pt_cex(6), col = "#555555")
  s <- st_drop_geometry(w$stops)[j, ]
  stop_list(s, b[1], f(15.5), u, rows = max(3, ceiling(nrow(s) / 2)))
  page_note(b[1], f(w$foot - 3))
  grDevices::dev.off()
}

#' Step 13: maps to print
#'
#' @param cfg Settings from [eem_config()].
#' @param what Any of `"vergelijking"`, `"wandelkaart"`, `"drie_dagen"`
#'   (walking maps of the three-day routes) and `"a0"`.
#' @param codes Route codes for the walking maps.
#' @param background Backgrounds of the poster; one file for each.
#' @return Paths of the files, invisibly.
step_print <- function(cfg = eem_config(), what = c("vergelijking", "wandelkaart", "drie_dagen", "a0"), codes = c("V", "L", "H"), background = c("rem", "schrijfkaart")) {
  dtm_file <- file.path(cfg$raw, "ahn_5m", "ahn_dtm_5m_filled.tif")
  rem_file <- file.path(cfg$out, "rem", "eemsysteem_rem_5m.tif")
  if (!all(file.exists(dtm_file, rem_file))) {
    stop("Run step 11 first (run_pipeline.R 11): the print maps use its 5 m terrain and REM.")
  }
  dir.create(file.path(cfg$out, "print"), recursive = TRUE, showWarnings = FALSE)
  dtm <- terra::rast(dtm_file)
  rem <- terra::rast(rem_file)
  lay <- print_layers(cfg)
  out <- character()
  if ("vergelijking" %in% what) out <- c(out, print_comparison(cfg, lay, dtm, rem))
  if ("wandelkaart" %in% what) out <- c(out, map_chr(codes, \(k) print_walking_map(cfg, lay, dtm, rem, k)))
  if ("drie_dagen" %in% what) {
    out <- c(out, map_chr(intersect(codes, lay$days$route), \(k) print_walking_map(cfg, lay, dtm, rem, k, three_days = TRUE)))
  }
  if ("a0" %in% what) out <- c(out, map_chr(background, \(b) print_poster(cfg, lay, dtm, rem, b)))
  message(paste("->", out, collapse = "\n"))
  invisible(out)
}
