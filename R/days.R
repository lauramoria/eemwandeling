# Shorter starts of the routes, split over three days (data/dagindeling.csv).

#' Length of each day of the shorter routes
#'
#' The days run from stop to stop; their length follows from the distance of
#' the stops along the route, so it changes along with the routes.
#'
#' @param days Data frame `route`, `naam`, `dag`, `van`, `tot` (stop ids).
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

#' Read the shorter routes
#'
#' @param cfg Settings from [eem_config()].
#' @param stops See [day_lengths()]; a geometry column is dropped.
#' @return See [day_lengths()].
read_days <- function(cfg, stops) {
  read_csv(file.path(cfg$data, "dagindeling.csv"), show_col_types = FALSE) |>
    day_lengths(st_drop_geometry(stops))
}
