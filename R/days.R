# Routes of about 40 km in three days (data/dagindeling.csv), with two stops a
# day. A day starts and ends at a stop, or at a start point from
# data/startpunten.csv where a route has no stop at a good place to begin.

#' Length of each day of the three-day routes
#'
#' The days run from stop to stop; their length follows from the distance of
#' the stops along the route, so it changes along with the routes.
#'
#' @param days Data frame `route`, `naam`, `dag`, `van`, `tot` (stop ids);
#'   other columns, such as `stops`, are kept.
#' @param stops Data frame `route`, `profiel`, `id`, `naam`, `km_langs_route`.
#' @return `days` for every route profile, with `profiel`, `km_van`, `km_tot`,
#'   `km`, and the names of the stops `van_naam` and `tot_naam`.
day_lengths <- function(days, stops) {
  at <- stops |>
    select(route, profiel, id, stop = naam, km = km_langs_route)
  out <- days |>
    left_join(at, by = c("route", "van" = "id"), relationship = "many-to-many") |>
    rename(van_naam = stop, km_van = km) |>
    left_join(at, by = c("route", "profiel", "tot" = "id")) |>
    rename(tot_naam = stop, km_tot = km) |>
    mutate(km = round(km_tot - km_van, 1)) |>
    arrange(route, profiel, dag)
  if (anyNA(out$km) || any(out$km <= 0)) {
    stop("data/dagindeling.csv: stops must lie on the route, in walking order.")
  }
  out
}

#' Distance of the start points along their route
#'
#' @param starts Data frame `id`, `route`, `naam`, `x_rd`, `y_rd`.
#' @param routes sf of route lines (RD) with `route` and `profiel`.
#' @return Data frame `route`, `profiel`, `id`, `naam`, `km_langs_route`, one
#'   row per start point and route profile.
start_km <- function(starts, routes) {
  if (nrow(starts) == 0) {
    return(tibble(route = character(), profiel = character(), id = character(), naam = character(), km_langs_route = numeric()))
  }
  pts <- st_as_sf(starts, coords = c("x_rd", "y_rd"), crs = st_crs(routes), remove = FALSE)
  rp <- st_drop_geometry(routes)[c("route", "profiel")]
  rp <- rp[rp$route %in% pts$route, ]
  pmap(rp, \(route, profiel) {
    p <- pts[pts$route == route, ]
    line <- st_geometry(routes[routes$route == route & routes$profiel == profiel, ])[1]
    tibble(
      route = rep(route, nrow(p)), profiel = rep(profiel, nrow(p)), id = p$id, naam = p$naam,
      km_langs_route = km_along(line, st_geometry(p), first_pass = TRUE)
    )
  }) |>
    bind_rows()
}

#' Read the three-day routes
#'
#' @param cfg Settings from [eem_config()].
#' @param stops See [day_lengths()]; a geometry column is dropped.
#' @param routes Route lines, see [start_km()]; by default from
#'   work/routes.gpkg, only read when there are start points.
#' @return See [day_lengths()], with the RD coordinates of the start and end of
#'   each day (`van_x`, `van_y`, `tot_x`, `tot_y`).
read_days <- function(cfg, stops, routes = NULL) {
  starts <- read_starts(cfg)
  if (nrow(starts) > 0 && is.null(routes)) {
    routes <- read_layer(file.path(cfg$work, "routes.gpkg"), "routes")
  }
  at <- bind_rows(
    st_drop_geometry(stops) |> select(route, profiel, id, naam, km_langs_route),
    start_km(starts, routes)
  )
  xy <- bind_rows(
    read_csv(file.path(cfg$data, "stopplaatsen.csv"), show_col_types = FALSE) |> select(id, x_rd, y_rd),
    select(starts, id, x_rd, y_rd)
  ) |>
    distinct(id, .keep_all = TRUE)
  read_csv(file.path(cfg$data, "dagindeling.csv"), show_col_types = FALSE, col_types = cols(.default = "c", dag = "i")) |>
    day_lengths(at) |>
    left_join(rename(xy, van_x = x_rd, van_y = y_rd), by = c("van" = "id")) |>
    left_join(rename(xy, tot_x = x_rd, tot_y = y_rd), by = c("tot" = "id"))
}

#' Read the start points of the three-day routes
#'
#' @param cfg Settings from [eem_config()].
#' @return Data frame `id`, `route`, `naam`, `x_rd`, `y_rd`, `toelichting`;
#'   empty when data/startpunten.csv is absent.
read_starts <- function(cfg) {
  f <- file.path(cfg$data, "startpunten.csv")
  if (!file.exists(f)) {
    return(tibble(id = character(), route = character(), naam = character(), x_rd = numeric(), y_rd = numeric(), toelichting = character()))
  }
  read_csv(f, show_col_types = FALSE, col_types = cols(.default = "c", x_rd = "d", y_rd = "d"))
}

#' Names of the stops of a day, as text
#'
#' @param ids Stop ids separated by `;`, as in the column `stops`.
#' @param stops Data frame with `id` and `naam`.
#' @return Text such as `"Groot Stoutenburg en Bloeidaal"`, or `""`.
day_stops_text <- function(ids, stops) {
  map_chr(ids, \(x) {
    if (is.na(x) || !nzchar(x)) {
      return("")
    }
    id <- strsplit(x, ";", fixed = TRUE)[[1]]
    nm <- stops$naam[match(id, stops$id)]
    nm <- ifelse(is.na(nm), id, nm)
    if (length(nm) == 1) nm else paste(paste(nm[-length(nm)], collapse = ", "), "en", nm[length(nm)])
  })
}
