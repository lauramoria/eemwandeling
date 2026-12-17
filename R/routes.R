# Step 03: walking routes through the stops, over the path network (OSM by
# default, see `cfg$network_layer`), drawn towards the water.
#
# Marked walking routes (Klompenpaden, streekpaden) get a bonus factor
# (`cfg$profiles[[..]]$wandelroute`).
#
# Method: the road centre lines form a network. Each edge costs
#   length * road-class factor * (1 + pull * min(distance_to_water / water_pull_scale_m, 12))
# so quiet paths close to the Eem-system waterways are preferred. The route
# visits, in order, every stop with via = "ja" (data/stopplaatsen.csv); stops
# with via = "nee" are short side trips. Optional route points
# (data/routepunten.csv) steer the route between two stops without being a stop.
#
# Paths that field checks (data/veldcontroles) judged not walkable cost
# `cfg$field_check_penalty` times more; check points judged fine are dropped.
#
# Inputs : work/lagen.gpkg, data/stopplaatsen.csv, data/routepunten.csv (optional),
#          data/extra_controlepunten.csv (optional, hand-made check points),
#          data/veldcontroles/*.gpkg
#          and data/veldcontroles_status.csv (optional)
# Outputs: work/routes.gpkg (routes, stopplaatsen_per_route, controlepunten),
#          output/Eemwandeling_controlepunten.csv,
#          output/Eemwandeling_route_vergelijking.csv, output/*.gpx,
#          data/veldcontroles_status.csv (when there are field checks)

unpaved <- c("onverhard", "half verhard")


# Helpers --------------------------------------------------------------------------------

#' Classify road segments for the cost factors
#'
#' @param typeweg Road type (`typeweg`).
#' @param gebruik Main traffic use (`hoofdverkeersgebruik`).
#' @param verharding Surface type (`verhardingstype`).
#' @return Character vector of classes matching the names in `profiles[[..]]$factor`.
edge_class <- function(typeweg, gebruik, verharding) {
  case_when(
    verharding %in% unpaved ~ "onverhard",
    gebruik %in% "voetgangers" ~ "voetpad",
    gebruik %in% "fietsers, bromfietsers" ~ "fietspad",
    gebruik %in% "busverkeer" ~ "busverkeer",
    typeweg %in% c("straat", "lokale weg", "regionale weg") ~ typeweg,
    .default = "overig"
  )
}

#' Start and end coordinates of each line, rounded to whole metres
#'
#' @param lines An sfc of LINESTRINGs.
#' @return A tibble with columns `x0`, `y0`, `x1`, `y1`, one row per line.
line_ends <- function(lines) {
  st_coordinates(lines) |>
    as_tibble() |>
    group_by(L1) |>
    summarise(
      x0 = round(first(X)), y0 = round(first(Y)),
      x1 = round(last(X)), y1 = round(last(Y)),
      .groups = "drop"
    ) |>
    arrange(L1) |>
    select(-L1)
}

#' Build the routable walking network
#'
#' Nodes are segment end points rounded to whole metres. Self-loops are dropped, of
#' parallel edges between the same two nodes the shortest is kept, and only the largest
#' connected component is returned. Edges keep the row index `i` of the segment in
#' `wegen` and one weight column `w_<profile>` per profile.
#'
#' @param wegen sf of LINESTRING road segments with columns `typeweg`,
#'   `hoofdverkeersgebruik`, `verhardingstype` and optionally `wandelroute`.
#' @param dist Distance (m) from each segment's midpoint to the Eem-system water.
#' @param profiles Route profiles (`cfg$profiles`).
#' @param water_pull_scale_m Distance scale of the pull towards the water.
#' @param penalty Extra cost factor per segment (1 = none), e.g. for paths that
#'   field checks found not walkable.
#' @return An undirected sfnetwork with spatially implicit edges.
build_network <- function(wegen, dist, profiles, water_pull_scale_m, penalty = 1) {
  len <- as.numeric(st_length(wegen))
  cls <- edge_class(wegen$typeweg, wegen$hoofdverkeersgebruik, wegen$verhardingstype)
  on_route <- if ("wandelroute" %in% names(wegen)) !is.na(wegen$wandelroute) else rep(FALSE, nrow(wegen))

  weights <- imap(profiles, \(p, name) {
    len * unname(p$factor[cls]) * if_else(on_route, p$wandelroute, 1) *
      (1 + p$pull * pmin(dist / water_pull_scale_m, 12)) * penalty
  }) |>
    set_names(\(n) paste0("w_", n)) |>
    as_tibble()

  ends <- line_ends(st_geometry(wegen))
  nodes <- bind_rows(
    select(ends, x = x0, y = y0),
    select(ends, x = x1, y = y1)
  ) |>
    distinct() |>
    mutate(node = row_number())

  edges <- ends |>
    mutate(i = row_number(), L = len) |>
    bind_cols(weights) |>
    left_join(rename(nodes, from = node), by = c(x0 = "x", y0 = "y")) |>
    left_join(rename(nodes, to = node), by = c(x1 = "x", y1 = "y")) |>
    filter(from != to) |>
    # undirected: keep the shortest of parallel edges (first one on ties)
    mutate(a = pmin(from, to), b = pmax(from, to)) |>
    arrange(a, b, L, i) |>
    distinct(a, b, .keep_all = TRUE) |>
    arrange(i) |>
    select(from, to, i, L, starts_with("w_"))

  nodes_sf <- st_as_sf(select(nodes, x, y), coords = c("x", "y"), crs = st_crs(wegen))

  sfnetwork(nodes_sf, edges, directed = FALSE, edges_as_lines = FALSE, force = TRUE) |>
    activate("nodes") |>
    filter(tidygraph::group_components() == 1) # component 1 is the largest
}

#' Shortest path between two nodes
#'
#' Works with sfnetworks 0.6 (`node_paths`/`edge_paths`) and 1.x
#' (`node_path`/`edge_path`).
#'
#' @param net The sfnetwork from [build_network()].
#' @param from,to Node indices.
#' @param weights Numeric edge weights.
#' @return A list with integer vectors `nodes` and `edges` (indices in `net`).
shortest_path <- function(net, from, to, weights) {
  args <- list(net, from = from, to = to, weights = weights)
  if ("return_geometry" %in% names(formals(st_network_paths))) {
    args$return_geometry <- FALSE
  }
  p <- suppressWarnings(do.call(st_network_paths, args))
  pick <- \(nm) as.integer(p[[intersect(nm, names(p))[1]]][[1]])
  list(nodes = pick(c("node_path", "node_paths")), edges = pick(c("edge_path", "edge_paths")))
}

#' Append a coordinate matrix to another, sharing the joint vertex
#'
#' @param acc Accumulated coordinates (matrix with columns X, Y), possibly empty.
#' @param new Coordinates to append.
#' @return The combined matrix.
append_coords <- function(acc, new) {
  if (nrow(acc) == 0) new else rbind(acc, new[-1, , drop = FALSE])
}

#' Coordinates and segment indices of the shortest path between two nodes
#'
#' The original segment geometries are concatenated, each oriented so it starts at the
#' node the path arrives from.
#'
#' @param net The sfnetwork from [build_network()].
#' @param node_xy Matrix of rounded node coordinates (columns x, y) of `net`.
#' @param edge_i Segment index `i` per edge of `net`.
#' @param wegen sf of road segments.
#' @param from,to Node indices.
#' @param weights Numeric edge weights of the profile.
#' @return A list with `coords` (matrix X, Y) and `ids` (row indices in `wegen`).
path_line <- function(net, node_xy, edge_i, wegen, from, to, weights) {
  p <- shortest_path(net, from, to, weights)
  coords <- matrix(numeric(0), ncol = 2, dimnames = list(NULL, c("X", "Y")))
  ids <- edge_i[p$edges]
  for (k in seq_along(ids)) {
    c_k <- st_coordinates(st_geometry(wegen)[ids[k]])[, c("X", "Y"), drop = FALSE]
    if (any(round(c_k[1, ]) != node_xy[p$nodes[k], ])) {
      c_k <- c_k[nrow(c_k):1, , drop = FALSE]
    }
    coords <- append_coords(coords, c_k)
  }
  list(coords = coords, ids = ids)
}

#' Split a geometry into its POINT parts
#'
#' Mirrors shapely's `getattr(g, "geoms", [g])` followed by a filter on points.
#'
#' @param g An sfc of length one.
#' @return An sfc of POINTs (possibly empty).
point_parts <- function(g) {
  if (length(g) == 0) {
    return(g)
  }
  type <- as.character(st_geometry_type(g))
  if (type == "GEOMETRYCOLLECTION") {
    g <- st_collection_extract(g, "POINT", warn = FALSE)
    type <- if (length(g) > 0) as.character(st_geometry_type(g)[1]) else "EMPTY"
  }
  if (type %in% c("POINT", "MULTIPOINT")) suppressWarnings(st_cast(g, "POINT")) else g[0]
}

#' Position of points along a line, in km
#'
#' Like `st_line_project()`, but where the route passes the same place twice
#' (out and back along one path) the first pass is taken: the first segment
#' whose distance is within `tol` metres of the nearest one. Without this, the
#' choice between the two passes depends on rounding noise in the coordinates.
#'
#' @param line An sfc LINESTRING.
#' @param pts An sfc of POINTs.
#' @param tol Tolerance in metres.
#' @param first_pass Take the first pass (`TRUE`, used for stops) or the
#'   plain nearest point (`FALSE`, as GEOS, used for crossings).
#' @return Numeric vector, rounded to 0.1 km.
km_along <- function(line, pts, tol = 0.5, first_pass = FALSE) {
  if (!first_pass) {
    return(round(st_line_project(line, pts) / 1000, 1))
  }
  xy <- st_coordinates(line)[, c("X", "Y"), drop = FALSE]
  a <- xy[-nrow(xy), , drop = FALSE]
  v <- xy[-1, , drop = FALSE] - a
  seg_len2 <- rowSums(v^2)
  start <- c(0, cumsum(sqrt(seg_len2)))[seq_len(nrow(a))]
  pxy <- st_coordinates(pts)[, c("X", "Y"), drop = FALSE]
  d <- map_dbl(seq_len(nrow(pxy)), \(k) {
    w <- sweep(-a, 2, -pxy[k, ])
    t <- ifelse(seg_len2 > 0, pmin(pmax(rowSums(w * v) / seg_len2, 0), 1), 0)
    dist <- sqrt(rowSums((w - t * v)^2))
    i <- which(dist <= min(dist) + tol)[1]
    start[i] + t[i] * sqrt(seg_len2[i])
  })
  round(d / 1000, 1)
}

#' Write a route with its stops as GPX 1.1
#'
#' @param path Output file.
#' @param name Track name.
#' @param line An sfc LINESTRING in WGS84.
#' @param stops sf of POINTs in WGS84 with columns `name` and `desc`.
#' @return `path`, invisibly.
write_gpx <- function(path, name, line, stops) {
  pxy <- st_coordinates(stops)
  wpts <- str_c(
    sprintf(
      '<wpt lat="%.6f" lon="%.6f"><name>%s</name><desc>%s</desc></wpt>\n',
      pxy[, "Y"], pxy[, "X"], xml_escape(stops$name), xml_escape(stops$desc)
    ),
    collapse = ""
  )
  lxy <- st_coordinates(line)
  trk <- str_c(sprintf('<trkpt lat="%.6f" lon="%.6f"/>', lxy[, "Y"], lxy[, "X"]), collapse = "")
  txt <- str_c(
    '<?xml version="1.0" encoding="UTF-8"?>\n',
    '<gpx version="1.1" creator="eemwandeling-kaart" xmlns="http://www.topografix.com/GPX/1/1">\n',
    wpts, "<trk><name>", xml_escape(name), "</name><trkseg>", trk, "</trkseg></trk>\n</gpx>\n"
  )
  write_file(txt, path)
  invisible(path)
}

#' Field checks for one route: crossings with main roads/railways and longer stretches
#' along roads with mixed traffic
#'
#' @param line An sfc LINESTRING of the route.
#' @param sub sf of the road segments the route uses.
#' @param hw_sp sf of main roads and railways with columns `wat` and `naam`.
#' @return A tibble with columns `km`, `soort`, `omschrijving`, `geometry`.
route_checks <- function(line, sub, hw_sp) {
  crossings <- hw_sp[st_intersects(hw_sp, line, sparse = FALSE)[, 1], ]
  out_cross <- map(seq_len(nrow(crossings)), \(k) {
    x <- crossings[k, ]
    pts <- point_parts(st_intersection(line, st_geometry(x)))
    if (length(pts) == 0) {
      return(NULL)
    }
    advice <- case_when(
      str_detect(x$wat, "autosnelweg") ~ "via een onder- of overgang; controleren of die voor wandelaars open is.",
      x$wat == "spoorlijn" ~ "spoorwegovergang of onderdoorgang; veilig oversteken controleren.",
      .default = "veilig oversteken controleren (oversteekplaats, verkeersdrukte)."
    )
    naam <- if (!is.na(x$naam)) str_c(" (", x$naam, ")") else ""
    tibble(
      km = km_along(line, pts),
      soort = "kruising",
      omschrijving = str_c("Kruising met ", x$wat, naam, ": ", advice),
      geometry = pts
    )
  })

  mixed <- sub |>
    filter(
      hoofdverkeersgebruik %in% "gemengd verkeer",
      typeweg %in% c("regionale weg", "lokale weg")
    )
  out_mixed <- list()
  if (nrow(mixed) > 0) {
    u <- st_union(mixed)
    b <- st_buffer(st_buffer(u, 1, nQuadSegs = 16), -0.5, nQuadSegs = 16)
    # as in the Python version: one part per polygon of the buffered union, or the
    # unbuffered union itself when that buffer is a single polygon
    parts <- if (as.character(st_geometry_type(b)) == "MULTIPOLYGON") st_cast(b, "POLYGON") else u
    out_mixed <- map(seq_along(parts), \(k) {
      zone <- st_buffer(parts[k], 2, nQuadSegs = 16)
      seg <- st_intersection(line, zone)
      len <- if (length(seg) > 0) as.numeric(st_length(seg)) else 0
      if (len <= 400) {
        return(NULL)
      }
      nm <- mixed$naam[st_intersects(mixed, zone, sparse = FALSE)[, 1]] |>
        discard(is.na) |>
        unique() |>
        sort(method = "radix") |>
        str_c(collapse = ", ") |>
        str_sub(1, 80)
      ctr <- if (as.character(st_geometry_type(seg)) == "LINESTRING") {
        st_line_interpolate(seg, 0.5, normalized = TRUE)
      } else {
        st_centroid(seg)
      }
      tibble(
        km = km_along(line, ctr),
        soort = "langs weg",
        omschrijving = str_c(
          sprintf("Circa %.1f km over een weg met gemengd verkeer", len / 1000),
          if (nzchar(nm)) str_c(" (", nm, ")") else "",
          ": berm, verkeer en alternatief pad controleren."
        ),
        geometry = ctr
      )
    })
  }

  bind_rows(c(out_cross, out_mixed))
}

#' Hand-made check points, placed on a route
#'
#' Each point of `extra` for this route is moved to the nearest point of the
#' route line and gets its km along the route.
#'
#' @param line An sfc LINESTRING of the route.
#' @param extra sf of points with columns `route` and `omschrijving`
#'   (data/extra_controlepunten.csv), or `NULL`.
#' @param code Route code.
#' @return A tibble with columns `km`, `soort`, `omschrijving`, `geometry`.
extra_checks <- function(line, extra, code) {
  pts <- if (is.null(extra)) NULL else extra[extra$route == code, ]
  if (is.null(pts) || nrow(pts) == 0) {
    # with a geometry column: bind_rows() of points and a tibble without one fails in {vctrs} 0.7
    return(tibble(km = numeric(), soort = character(), omschrijving = character(), geometry = st_sfc(crs = st_crs(line))))
  }
  on_line <- st_nearest_points(st_geometry(pts), line) |>
    st_cast("POINT") |>
    (\(p) p[c(FALSE, TRUE)])()
  tibble(
    km = km_along(line, on_line),
    soort = "pad langs beek",
    omschrijving = pts$omschrijving,
    geometry = on_line
  )
}

#' Points a route passes, in walking order
#'
#' The stops with via = "ja" of the route, with the route points in between
#' (placed by `volgorde`, so 6.5 lies between stops 6 and 7), followed by the
#' stops of the common Eem part.
#'
#' @param stops sf of points with columns `id`, `route`, `volgorde` and `via`.
#' @param steer sf of points with columns `route` and `volgorde`
#'   (data/routepunten.csv), or `NULL`.
#' @param code Route code.
#' @return An sf of points with column `id` (`NA` for route points).
via_points <- function(stops, steer, code) {
  pick <- \(r) {
    s <- stops |>
      filter(route == r, via == "ja") |>
      select(id, volgorde)
    p <- if (is.null(steer)) NULL else steer |> filter(route == r) |> transmute(id = NA_character_, volgorde)
    if (is.null(p) || nrow(p) == 0) arrange(s, volgorde) else arrange(bind_rows(s, p), volgorde)
  }
  bind_rows(pick(code), pick("E"))
}

#' Statistics per route part
#'
#' @param p sf of the road segments of the part.
#' @param dist_p Distance to water (m) of those segments.
#' @return A one-row tibble.
part_stats <- function(p, dist_p) {
  len <- as.numeric(st_length(p))
  total <- sum(len)
  onv <- p$verhardingstype %in% unpaved
  voet <- p$hoofdverkeersgebruik %in% "voetgangers" & !onv
  fiets <- p$hoofdverkeersgebruik %in% "fietsers, bromfietsers" & !onv
  km <- \(m) round(sum(len[m]) / 1000, 1)
  tibble(
    km = round(total / 1000, 1),
    km_wandelroute = if ("wandelroute" %in% names(p)) km(!is.na(p$wandelroute)) else 0,
    km_voetpad = km(voet),
    km_fietspad = km(fiets),
    km_onverhard = km(onv),
    km_weg = km(!(onv | voet | fiets)),
    pct_pad_of_onverhard = round(100 * sum(len[onv | voet | fiets]) / total),
    pct_onverhard = round(100 * sum(len[onv]) / total),
    pct_binnen_150m_water = round(100 * sum(len[dist_p < 150]) / total)
  )
}

# Main ------------------------------------------------------------------------------------

#' Step 03: calculate the routes for all profiles and write the outputs
#'
#' @param cfg Settings from [eem_config()].
#' @return Invisibly, a list with the `routes`, `stops`, `checks` and `stats` tables.
step_routes <- function(cfg = eem_config()) {
  ensure_dirs(cfg)
  profiles <- cfg$profiles
  crs_rd <- cfg$crs
  work_dir <- cfg$work
  out_dir <- cfg$out
  data_dir <- cfg$data
  gp <- file.path(work_dir, "lagen.gpkg")

  wegen <- read_layer(gp, cfg$network_layer) |>
    st_cast("MULTILINESTRING", warn = FALSE) |>
    st_cast("LINESTRING", warn = FALSE)
  rownames(wegen) <- NULL

  water <- bind_rows(
    read_layer(gp, "eem_systeem_lijn") |> select(naam),
    read_layer(gp, "eem_systeem_vlak") |> select(naam)
  ) |>
    filter(!naam %in% cfg$water_excluded) |>
    st_union()
  water_150 <- st_buffer(water, 150, nQuadSegs = 16)

  # distance from each segment's midpoint to the nearest Eem-system water
  mids <- st_line_interpolate(st_geometry(wegen), 0.5, normalized = TRUE)
  dist <- as.numeric(st_distance(mids, water)[, 1])

  # field checks (data/veldcontroles): avoid paths judged not walkable
  field <- read_field_checks(cfg)
  penalty <- rep(1, nrow(wegen))
  avoid <- avoid_segments(wegen, field, cfg$field_check_radius_m)
  penalty[avoid] <- cfg$field_check_penalty
  if (nrow(field) > 0) {
    message(sprintf("Field checks: %d, paths avoided: %d", nrow(field), length(avoid)))
    write_field_check_status(field, cfg$field_checks_status)
  }

  net <- build_network(wegen, dist, profiles, cfg$water_pull_scale_m, penalty)
  nodes <- st_as_sf(net, "nodes")
  node_xy <- st_coordinates(nodes)[, c("X", "Y")]
  edge_tbl <- net |> activate("edges") |> as_tibble()

  stops <- read_csv(file.path(data_dir, "stopplaatsen.csv"), show_col_types = FALSE) |>
    st_as_sf(coords = c("x_rd", "y_rd"), crs = crs_rd, remove = FALSE)

  hw <- read_layer(gp, "hoofdwegen") |>
    mutate(
      nummer = coalesce(as.character(awegnummer), as.character(nwegnummer)),
      wat = str_c(typeweg, if_else(!is.na(nummer) & nzchar(nummer), str_c(" ", nummer), ""))
    )
  sp <- read_layer(gp, "spoor") |>
    mutate(wat = "spoorlijn", naam = NA_character_)
  hw_sp <- bind_rows(
    hw |> filter(typeweg %in% c("autosnelweg", "hoofdweg")) |> select(wat, naam, hoogteniveau),
    sp |> select(wat, naam, hoogteniveau)
  )

  # hand-made check points (optional): route, x_rd, y_rd, omschrijving
  extra_file <- file.path(data_dir, "extra_controlepunten.csv")
  extra <- if (file.exists(extra_file)) {
    read_csv(extra_file, show_col_types = FALSE) |>
      st_as_sf(coords = c("x_rd", "y_rd"), crs = crs_rd)
  }

  # route points that steer the route between stops (optional)
  steer_file <- file.path(data_dir, "routepunten.csv")
  steer <- if (file.exists(steer_file)) {
    read_csv(steer_file, show_col_types = FALSE) |>
      st_as_sf(coords = c("x_rd", "y_rd"), crs = crs_rd)
  }

  stop_cols <- c("id", "naam", "categorie", "verhaal", "via", "positie", "bron", "let_op", "goed", "speelt")
  routes <- list()
  stop_rows <- list()
  stats <- list()
  checks <- list()

  for (prof in names(profiles)) {
    w <- edge_tbl[[paste0("w_", prof)]]
    for (code in names(cfg$routes)) {
      title <- cfg$routes[[code]]
      s <- bind_rows(
        stops |> filter(route == code) |> arrange(volgorde),
        stops |> filter(route == "E") |> arrange(volgorde)
      )
      via <- via_points(stops, steer, code)
      snapped <- st_nearest_feature(via, nodes)

      coords <- matrix(numeric(0), ncol = 2, dimnames = list(NULL, c("X", "Y")))
      ids <- integer(0)
      split <- NULL
      for (k in seq_len(nrow(via) - 1)) {
        leg <- path_line(net, node_xy, edge_tbl$i, wegen, snapped[k], snapped[k + 1], w)
        coords <- append_coords(coords, leg$coords)
        ids <- c(ids, leg$ids)
        if (via$id[k + 1] %in% "E01") {
          split <- length(ids)
        }
      }
      line <- st_sfc(st_linestring(coords), crs = crs_rd)
      line_km <- as.numeric(st_length(line)) / 1000

      sub <- wegen[ids, ]
      sub_len <- as.numeric(st_length(sub))
      km_onv <- sum(sub_len[sub$verhardingstype %in% unpaved]) / 1000
      km_pad <- sum(sub_len[sub$hoofdverkeersgebruik %in% c("voetgangers", "fietsers, bromfietsers")]) / 1000
      near <- sum(as.numeric(st_length(st_intersection(line, water_150)))) / (line_km * 1000)

      routes[[length(routes) + 1]] <- tibble(
        profiel = prof,
        route = code,
        pct_binnen_150m_water = as.integer(round(100 * near)),
        naam = title,
        km = round(line_km, 1),
        km_onverhard = round(km_onv, 1),
        km_fiets_voetpad = round(km_pad, 1),
        geometry = line
      )

      stop_rows[[length(stop_rows) + 1]] <- s |>
        st_drop_geometry() |>
        select(all_of(stop_cols)) |>
        mutate(
          profiel = prof,
          route = code,
          km_langs_route = km_along(line, st_geometry(s), first_pass = TRUE),
          afstand_tot_route_m = as.integer(round(as.numeric(st_distance(st_geometry(s), line)[, 1]))),
          geometry = st_geometry(s)
        )

      # without an E01 stop both parts cover the whole route, as in the Python version
      first_part <- if (is.null(split)) seq_along(ids) else seq_len(split)
      second_part <- if (is.null(split)) seq_along(ids) else setdiff(seq_along(ids), seq_len(split))
      parts <- list(`bovenloop tot Amersfoort` = ids[first_part], Eem = ids[second_part])
      stats[[length(stats) + 1]] <- imap(parts, \(sel, part) {
        part_stats(wegen[sel, ], dist[sel]) |>
          mutate(profiel = prof, route = code, deel = part, .before = 1)
      }) |>
        bind_rows()

      checks[[length(checks) + 1]] <- bind_rows(route_checks(line, sub, hw_sp), extra_checks(line, extra, code)) |>
        mutate(profiel = prof, route = code, .before = 1)

      message(sprintf(
        "%s | %s: %.1f km (onverhard %.1f, fiets/voetpad %.1f, binnen 150 m van water %.0f%%)",
        prof, title, line_km, km_onv, km_pad, 100 * near
      ))
    }
  }

  routes_sf <- bind_rows(routes) |> st_as_sf(crs = crs_rd)
  stops_sf <- bind_rows(stop_rows) |> st_as_sf(crs = crs_rd)
  out_gpkg <- file.path(work_dir, "routes.gpkg")
  write_layer(routes_sf, out_gpkg, "routes")
  write_layer(stops_sf, out_gpkg, "stopplaatsen_per_route")

  # stop-specific notes from data/stopplaatsen.csv
  stop_notes <- stops_sf |>
    filter(coalesce(let_op, "") != "") |>
    transmute(
      profiel, route,
      km = km_langs_route,
      soort = "stop",
      omschrijving = str_c(id, " ", naam, ": ", let_op)
    ) |>
    as_tibble()

  checks_sf <- bind_rows(bind_rows(checks), stop_notes) |>
    mutate(
      wat = str_split_i(omschrijving, ":", 1) |> str_remove(" \\(.*\\)"),
      k = round(km)
    ) |>
    distinct(profiel, route, k, wat, .keep_all = TRUE) |>
    select(-k, -wat) |>
    arrange(profiel, route, km) |>
    st_as_sf(crs = crs_rd) |>
    annotate_check_points(field, cfg$field_check_radius_m)
  write_layer(checks_sf, out_gpkg, "controlepunten")
  checks_sf |>
    st_drop_geometry() |>
    write_csv(file.path(out_dir, "Eemwandeling_controlepunten.csv"), na = "")

  stats_df <- bind_rows(stats)
  write_csv(stats_df, file.path(out_dir, "Eemwandeling_route_vergelijking.csv"), na = "")
  print(as.data.frame(stats_df), row.names = FALSE)

  routes_wgs <- st_transform(routes_sf, 4326)
  stops_wgs <- st_transform(stops_sf, 4326)
  for (k in seq_len(nrow(routes_wgs))) {
    r <- routes_wgs[k, ]
    ss <- stops_wgs |>
      filter(route == r$route, profiel == r$profiel) |>
      mutate(name = str_c(id, " ", naam), desc = verhaal)
    fn <- file.path(out_dir, sprintf("Eemwandeling_route_%s_%s.gpx", cfg$gpx_names[[r$route]], r$profiel))
    write_gpx(fn, sprintf("%s (%s)", r$naam, profiles[[r$profiel]]$name), st_geometry(r), ss)
  }

  invisible(list(routes = routes_sf, stops = stops_sf, checks = checks_sf, stats = stats_df))
}

