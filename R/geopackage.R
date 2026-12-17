# Step 05: bundle everything into one GeoPackage for QGIS / QField.
#
# Output: output/Eemwandeling_kaartlagen.gpkg with layers routes,
#   stopplaatsen_per_route, stopplaatsen, controlepunten, water_en_mensen,
#   hoofdwegen, spoor, namen (TOP10NL places and areas), km_punten, rwzi,
#   eem_systeem_lijn, eem_systeem_vlak, waterlopen_lijn, waterlopen_vlak,
#   wegen_en_paden (within `cfg$paden_buffer_m` of a route), wandelroutes,
#   route_bgt, and aantekeningen (empty, for notes and photos in the field).

#' Kind of path for the map
#'
#' Unpaved beats foot path beats cycle path; the rest is road. OSM foot and
#' cycle paths that run alongside a street (at least 70 % within 14 m of a
#' road) are pavements ("stoep", "fietspad langs weg"): they stay in the
#' routing network but are not drawn as separate paths.
#'
#' @param wegen sf of road segments (OSM or TOP10NL attributes).
#' @return Character vector.
path_kind <- function(wegen) {
  soort <- case_when(
    wegen$verhardingstype %in% c("onverhard", "half verhard") ~ "onverhard pad",
    wegen$hoofdverkeersgebruik %in% "voetgangers" ~ "voetpad",
    wegen$hoofdverkeersgebruik %in% "fietsers, bromfietsers" ~ "fietspad",
    .default = "weg"
  )
  if (!"highway" %in% names(wegen)) {
    return(soort)
  }
  road_types <- c(
    "residential", "living_street", "service", "unclassified", "tertiary", "secondary",
    "primary", "tertiary_link", "secondary_link", "primary_link"
  )
  buffers <- st_buffer(st_geometry(wegen)[wegen$highway %in% road_types], 14, nQuadSegs = 16)
  fw <- which(wegen$highway %in% c("footway", "path", "cycleway", "pedestrian") & wegen$verhardingstype %in% "verhard")
  paths <- st_geometry(wegen)[fw]
  len <- pmax(as.numeric(st_length(paths)), 0.1)
  # length of each path inside the union of all road buffers; only the buffers
  # that touch a path matter, so union those few instead of all of them (same
  # result, much faster than intersecting with one huge polygon)
  near <- st_intersects(paths, buffers)
  len_in <- map_dbl(seq_along(paths), \(i) {
    if (length(near[[i]]) == 0) {
      return(0)
    }
    sum(as.numeric(st_length(st_intersection(paths[i], st_union(buffers[near[[i]]])))))
  })
  side <- fw[len_in / len >= 0.7]
  soort[side] <- if_else(soort[side] == "fietspad", "fietspad langs weg", "stoep")
  soort
}

#' Empty point layer for field notes
#'
#' @param crs CRS.
#' @return An sf with zero rows and typed columns.
notes_layer <- function(crs) {
  st_sf(
    titel = "", notitie = "", categorie = "", foto = "", auteur = "",
    datum = as.POSIXct("2026-01-01", tz = "UTC"),
    geometry = st_sfc(st_point(c(155000, 465000)), crs = crs)
  )[0, ]
}

#' Step 05: write output/Eemwandeling_kaartlagen.gpkg
#'
#' @param cfg Settings from [eem_config()].
#' @return Path of the GeoPackage, invisibly.
step_geopackage <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  gp <- file.path(cfg$out, "Eemwandeling_kaartlagen.gpkg")
  unlink(gp)
  lg <- file.path(cfg$work, "lagen.gpkg")
  rg <- file.path(cfg$work, "routes.gpkg")
  put <- \(x, layer) write_layer(x, gp, layer)

  routes <- read_layer(rg, "routes")
  stops <- read_layer(rg, "stopplaatsen_per_route")
  put(routes, "routes")
  put(stops, "stopplaatsen_per_route")
  route_list <- stops |>
    st_drop_geometry() |>
    group_by(id) |>
    summarise(routes = str_c(sort(unique(route), method = "radix"), collapse = ", "))
  stops |>
    distinct(id, .keep_all = TRUE) |>
    select(-route, -profiel, -km_langs_route, -afstand_tot_route_m) |>
    left_join(route_list, by = "id") |>
    relocate(geometry, .after = last_col()) |>
    put("stopplaatsen")

  put(read_layer(rg, "controlepunten"), "controlepunten")
  read_csv(file.path(cfg$data, "water_en_mensen.csv"), show_col_types = FALSE) |>
    st_as_sf(coords = c("x_rd", "y_rd"), crs = cfg$crs, remove = FALSE) |>
    st_set_geometry("geometry") |>
    put("water_en_mensen")
  for (l in c("hoofdwegen", "spoor", "namen")) put(read_layer(lg, l), l)

  km <- map(seq_len(nrow(routes)), \(k) {
    line <- st_geometry(routes)[k]
    ks <- seq(0, as.numeric(st_length(line)) %/% 1000, by = 5)
    st_sf(route = routes$route[k], profiel = routes$profiel[k], km = ks, geometry = st_line_interpolate(rep(line, length(ks)), ks * 1000))
  }) |>
    bind_rows()
  put(km, "km_punten")

  rz <- read_layer(lg, "rwzi")
  st_geometry(rz) <- st_point_on_surface(st_geometry(rz))
  put(rz, "rwzi")
  for (l in c("eem_systeem_lijn", "eem_systeem_vlak")) put(read_layer(lg, l), l)
  water <- read_layer(lg, "water")
  put(filter(water, soort == "lijn"), "waterlopen_lijn")
  put(filter(water, soort == "vlak"), "waterlopen_vlak")

  wegen <- if (is.null(cfg$paden_buffer_m)) {
    read_layer(lg, cfg$network_layer)
  } else {
    area <- st_union(st_buffer(st_geometry(routes), cfg$paden_buffer_m, nQuadSegs = 16))
    read_layer(lg, cfg$network_layer, wkt_filter = st_as_text(area))
  }
  wegen$soort_pad <- path_kind(wegen)
  wegen |>
    st_drop_geometry() |>
    mutate(km = as.numeric(st_length(wegen)) / 1000) |>
    count(soort_pad, wt = km, name = "km") |>
    mutate(km = round(km)) |>
    print()
  put(relocate(wegen, geometry, .after = last_col()), "wegen_en_paden")

  # marked walking routes (Klompenpaden, streekpaden, LAW) and the BGT check
  if (has_layer(lg, "wandelroutes")) put(read_layer(lg, "wandelroutes"), "wandelroutes")
  if (has_layer(rg, "route_bgt")) put(read_layer(rg, "route_bgt"), "route_bgt")
  put(notes_layer(cfg$crs), "aantekeningen")
  message(sprintf("-> %s (%.1f MB)", gp, file.size(gp) / 1e6))
  invisible(gp)
}
