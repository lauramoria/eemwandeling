# Step 02: base layers in RD New (EPSG:28992).
#
# Inputs : data/raw/top10nl_*.geojson, data/rwzi_namen.csv
# Output : work/lagen.gpkg with layers hoofdwegen, spoor, namen, water,
#          eem_systeem_lijn, eem_systeem_vlak, rwzi, wegen

#' Read a raw download and project it to RD New
#'
#' @param cfg Settings from [eem_config()].
#' @param name File name in data/raw.
#' @return An sf object.
read_raw <- function(cfg, name) {
  read_layer(file.path(cfg$raw, name)) |>
    st_transform(cfg$crs)
}

#' Is a geometry a (multi)line?
#'
#' @param x sf or sfc.
#' @return Logical vector.
is_line <- function(x) {
  as.character(st_geometry_type(x)) %in% c("LINESTRING", "MULTILINESTRING")
}

#' Union the geometries per group
#'
#' Like geopandas `dissolve(by = ...)`: one row per value of `by`, sorted by
#' that value; the other columns are dropped.
#'
#' @param x sf object.
#' @param by Column name.
#' @param name Name of the group column in the result.
#' @return sf with columns `name` and `geometry`.
dissolve_by <- function(x, by, name = by) {
  x |>
    group_by(.data[[by]]) |>
    summarise(geometry = st_union(geometry), .groups = "drop") |>
    rename(!!name := all_of(by)) |>
    arrange(.data[[name]], .locale = "C") |>
    st_set_geometry("geometry")
}

#' Waterways with their Eem-system name
#'
#' @param lijn,vlak TOP10NL waterdeel lines and polygons.
#' @param eem_systeem Named character vector: TOP10NL name -> display name.
#' @return sf with the TOP10NL attributes plus `soort`, `naam` and `eem_systeem`.
water_layer <- function(lijn, vlak, eem_systeem) {
  bind_rows(mutate(lijn, soort = "lijn"), mutate(vlak, soort = "vlak")) |>
    mutate(
      naam = coalesce(na_if(naamnl, ""), na_if(naamofficieel, "")),
      eem_systeem = unname(eem_systeem[naam])
    ) |>
    select(-naamnl, -naamofficieel)
}

#' Treatment plants (rwzi) with names from data/rwzi_namen.csv
#'
#' TOP10NL only gives the type; each plant gets the name whose coordinates are
#' nearest to its centroid, if within 1.5 km. Named plants of the Eem system
#' are merged per name.
#'
#' @param rz TOP10NL functional areas of type "zuiveringsinstallatie".
#' @param names Data frame from data/rwzi_namen.csv.
#' @return sf with columns `naam`, `eem_systeem`, `toelichting`, `bron`.
rwzi_layer <- function(rz, names) {
  c_xy <- st_coordinates(st_centroid(st_geometry(rz)))
  idx <- map_int(seq_len(nrow(c_xy)), \(k) {
    d <- sqrt((names$x_rd - c_xy[k, 1])^2 + (names$y_rd - c_xy[k, 2])^2)
    i <- which.min(d)
    if (d[i] < 1500) i else NA_integer_
  })
  out <- st_sf(
    naam = if_else(is.na(idx), "zuiveringsinstallatie (buiten Eem-systeem of onbekend)", names$naam[idx]),
    eem_systeem = !is.na(idx) & names$eem_systeem[idx] %in% "ja",
    toelichting = if_else(is.na(idx), "Niet in de rwzi-lijst; functie niet gecontroleerd.", names$toelichting[idx]),
    geometry = st_geometry(rz)
  )
  named <- out |>
    filter(eem_systeem) |>
    group_by(naam) |>
    summarise(
      eem_systeem = first(eem_systeem), toelichting = first(toelichting),
      geometry = st_union(geometry), .groups = "drop"
    ) |>
    arrange(naam, .locale = "C")
  bind_rows(named, filter(out, !eem_systeem)) |>
    mutate(bron = "TOP10NL functioneel gebied 'zuiveringsinstallatie'; naam via data/rwzi_namen.csv") |>
    st_set_geometry("geometry")
}

#' Names of places and areas as points
#'
#' @param cfg Settings from [eem_config()].
#' @return sf with columns `naam`, `soort`, `type`, `aantalinwoners`.
names_layer <- function(cfg) {
  specs <- tribble(
    ~file, ~soort, ~tcol,
    "top10nl_plaats_vlak.geojson", "plaats", "typegebied",
    "top10nl_plaats_multivlak.geojson", "plaats", "typegebied",
    "top10nl_geografisch_gebied_vlak.geojson", "gebied", "typegeografischgebied",
    "top10nl_geografisch_gebied_multivlak.geojson", "gebied", "typegeografischgebied"
  )
  specs |>
    filter(file.exists(file.path(cfg$raw, file))) |>
    pmap(\(file, soort, tcol) {
      g <- read_raw(cfg, file)
      tibble(
        naam = coalesce(na_if(g$naamnl, ""), na_if(g$naamofficieel, "")),
        soort = soort,
        type = as.character(g[[tcol]]),
        aantalinwoners = if ("aantalinwoners" %in% names(g)) as.numeric(g$aantalinwoners) else NA_real_,
        geometry = st_point_on_surface(st_geometry(g))
      )
    }) |>
    bind_rows() |>
    distinct(naam, type, .keep_all = TRUE) |>
    st_as_sf(crs = cfg$crs)
}

#' Step 02: build work/lagen.gpkg
#'
#' @param cfg Settings from [eem_config()].
#' @return Path of the GeoPackage, invisibly.
step_layers <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  water <- water_layer(
    read_raw(cfg, "top10nl_waterdeel_lijn.geojson"),
    read_raw(cfg, "top10nl_waterdeel_vlak.geojson"),
    cfg$eem_systeem
  )
  kern <- water |>
    filter(!is.na(eem_systeem)) |>
    st_cast("GEOMETRY") |>
    explode()
  kl <- dissolve_by(filter(kern, is_line(kern)), "eem_systeem", "naam")
  kv <- dissolve_by(filter(kern, !is_line(kern)), "eem_systeem", "naam")

  rz <- rwzi_layer(
    read_raw(cfg, "top10nl_zuiveringsinstallatie.geojson"),
    read_csv(file.path(cfg$data, "rwzi_namen.csv"), show_col_types = FALSE)
  )

  wegen <- read_raw(cfg, "top10nl_wegdeel_hartlijn.geojson")
  wegen <- wegen[is_line(wegen), ]

  gp <- file.path(cfg$work, "lagen.gpkg")
  write_layer(read_raw(cfg, "top10nl_hoofdwegen.geojson"), gp, "hoofdwegen")
  write_layer(read_raw(cfg, "top10nl_spoor.geojson"), gp, "spoor")
  write_layer(names_layer(cfg), gp, "namen")
  write_layer(water, gp, "water")
  write_layer(kl, gp, "eem_systeem_lijn")
  write_layer(kv, gp, "eem_systeem_vlak")
  write_layer(rz, gp, "rwzi")
  write_layer(wegen, gp, "wegen")
  message(sprintf(
    "water %d, Eem-systeem %d+%d, rwzi %d, wegen %d -> %s",
    nrow(water), nrow(kl), nrow(kv), nrow(rz), nrow(wegen), gp
  ))
  invisible(gp)
}

#' Split multi-part geometries into single parts
#'
#' Like geopandas `explode()`: MULTI* and GEOMETRYCOLLECTION rows become one
#' row per part; attributes are repeated.
#'
#' @param x sf object.
#' @return sf object with single-part geometries.
explode <- function(x) {
  x <- st_cast(x, "GEOMETRY")
  type <- as.character(st_geometry_type(x))
  parts <- map2(st_geometry(x), type, \(g, t) {
    switch(t,
      MULTILINESTRING = map(seq_along(g), \(i) st_linestring(g[[i]])),
      MULTIPOLYGON = map(seq_along(g), \(i) st_polygon(g[[i]])),
      MULTIPOINT = map(seq_len(nrow(g)), \(i) st_point(g[i, ])),
      GEOMETRYCOLLECTION = as.list(g),
      list(g)
    )
  })
  n <- lengths(parts)
  out <- st_drop_geometry(x)[rep(seq_len(nrow(x)), n), , drop = FALSE]
  st_sf(out, geometry = st_sfc(unlist(parts, recursive = FALSE), crs = st_crs(x)))
}
