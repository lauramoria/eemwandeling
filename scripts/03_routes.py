"""Step 03: walking routes through the stops, over the path network (OSM by default, see config NETWERK), drawn towards the water.

Marked walking routes (Klompenpaden, streekpaden) get a bonus factor (PROFIELEN[..]["wandelroute"]).

Method: the TOP10NL road centre lines form a network. Each edge costs
  length * road-type factor * (1 + WATER_PULL * min(distance_to_water / WATER_PULL_SCALE_M, 12))
so quiet paths close to the Eem-system waterways are preferred. The route visits, in order,
every stop with via = 'ja' (data/stopplaatsen.csv); stops with via = 'nee' are short side trips.

Inputs : work/lagen.gpkg, data/stopplaatsen.csv
Outputs: work/routes.gpkg (routes, stopplaatsen), output/*.gpx
"""
import networkx as nx
import numpy as np
import pandas as pd
import geopandas as gpd
import shapely
from shapely.geometry import Point, LineString
from config import WORK, OUT, DATA, CRS, ROUTES, PROFIELEN, WATER_PULL_SCALE_M, NETWERK

key = lambda c: (round(c[0]), round(c[1]))


def edge_class(t, gb, v):
    if v in ("onverhard", "half verhard"):
        return "onverhard"
    if gb == "voetgangers":
        return "voetpad"
    if gb == "fietsers, bromfietsers":
        return "fietspad"
    if gb == "busverkeer":
        return "busverkeer"
    return t if t in ("straat", "lokale weg", "regionale weg") else "overig"


def build_graph(wegen, water):
    # distance from each road segment's midpoint to the nearest Eem-system water
    mids = wegen.geometry.interpolate(0.5, normalized=True)
    dist = mids.distance(water)
    G = nx.Graph()
    G.graph["dist"] = dist.values
    wr = wegen["wandelroute"].notna().values if "wandelroute" in wegen else np.zeros(len(wegen), bool)
    for i, (g, t, gb, v, d, on_route) in enumerate(zip(wegen.geometry, wegen.typeweg, wegen.hoofdverkeersgebruik,
                                                       wegen.verhardingstype, dist, wr)):
        a, b = key(g.coords[0]), key(g.coords[-1])
        if a == b:
            continue
        cls = edge_class(t, gb, v)
        ws = {f"w_{p}": g.length * P[cls] * (P["wandelroute"] if on_route else 1) * (1 + P["pull"] * min(d / WATER_PULL_SCALE_M, 12))
              for p, P in PROFIELEN.items()}
        if G.has_edge(a, b) and G[a][b]["L"] <= g.length:
            continue
        G.add_edge(a, b, L=g.length, i=i, **ws)
    return G.subgraph(max(nx.connected_components(G), key=len)).copy()


def path_line(G, wegen, a, b, profiel):
    path = nx.shortest_path(G, a, b, weight=f"w_{profiel}")
    coords, ids = [], []
    for u, v in zip(path[:-1], path[1:]):
        i = G[u][v]["i"]
        c = list(wegen.geometry.iloc[i].coords)
        if key(c[0]) != u:
            c = c[::-1]
        coords += c if not coords else c[1:]
        ids.append(i)
    return coords, ids


def write_gpx(path, name, line_wgs, stops_wgs):
    esc = lambda s: str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    wpts = "".join(f'<wpt lat="{p.y:.6f}" lon="{p.x:.6f}"><name>{esc(n)}</name><desc>{esc(d)}</desc></wpt>\n'
                   for p, n, d in stops_wgs)
    trk = "".join(f'<trkpt lat="{y:.6f}" lon="{x:.6f}"/>' for x, y in line_wgs.coords)
    path.write_text(f'<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="eemwandeling-kaart" '
                    f'xmlns="http://www.topografix.com/GPX/1/1">\n{wpts}<trk><name>{esc(name)}</name><trkseg>{trk}'
                    f'</trkseg></trk>\n</gpx>\n', encoding="utf-8")


def main():
    gp = WORK / "lagen.gpkg"
    wegen = gpd.read_file(gp, layer=NETWERK).explode(index_parts=False).reset_index(drop=True)
    water = pd.concat([gpd.read_file(gp, layer="eem_systeem_lijn"), gpd.read_file(gp, layer="eem_systeem_vlak")])
    water = water[~water.naam.isin(["Eemmeer", "Eemnesservaart"])].union_all()
    G = build_graph(wegen, water)
    nodes = np.array(list(G.nodes))
    tree = shapely.STRtree([Point(n) for n in nodes])
    snap = lambda x, y: tuple(nodes[tree.nearest(Point(x, y))])

    st = pd.read_csv(DATA / "stopplaatsen.csv")
    stops = gpd.GeoDataFrame(st, geometry=gpd.points_from_xy(st.x_rd, st.y_rd), crs=CRS)

    routes, stop_rows, stats, checks = [], [], [], []
    hw = gpd.read_file(gp, layer="hoofdwegen"); hw["wat"] = hw.typeweg + hw.awegnummer.fillna(hw.nwegnummer).map(lambda v: f" {v}" if isinstance(v, str) and v else "")
    sp = gpd.read_file(gp, layer="spoor"); sp["wat"] = "spoorlijn"; sp["naam"] = None
    hw_sp = pd.concat([hw[hw.typeweg.isin(["autosnelweg", "hoofdweg"])][["wat", "naam", "hoogteniveau", "geometry"]],
                       sp[["wat", "naam", "hoogteniveau", "geometry"]]], ignore_index=True)
    for prof in PROFIELEN:
      for code, title in ROUTES.items():
          s = pd.concat([stops[stops.route == code].sort_values("volgorde"),
                         stops[stops.route == "E"].sort_values("volgorde")])
          via = s[s.via == "ja"]
          coords, ids, split = [], [], None
          for (x0, y0), (x1, y1), dest in zip(zip(via.x_rd, via.y_rd), zip(via.x_rd[1:], via.y_rd[1:]), via.id[1:]):
              c, i = path_line(G, wegen, snap(x0, y0), snap(x1, y1), prof)
              coords += c if not coords else c[1:]
              ids += i
              if dest == "E01":
                  split = len(ids)
          line = LineString(coords)
          sub = wegen.iloc[ids]
          km_onv = sub[sub.verhardingstype.isin(["onverhard", "half verhard"])].length.sum() / 1000
          km_pad = sub[sub.hoofdverkeersgebruik.isin(["voetgangers", "fietsers, bromfietsers"])].length.sum() / 1000
          near = line.intersection(water.buffer(150)).length / line.length
          routes.append({"profiel": prof, "route": code, "pct_binnen_150m_water": round(100 * near), "naam": title, "km": round(line.length / 1000, 1),
                         "km_onverhard": round(km_onv, 1), "km_fiets_voetpad": round(km_pad, 1), "geometry": line})
          for _, r in s.iterrows():
              stop_rows.append({**{k: r[k] for k in ["id", "naam", "categorie", "verhaal", "via", "positie", "bron", "let_op", "goed", "speelt"]},
                                "profiel": prof, "route": code, "km_langs_route": round(line.project(r.geometry) / 1000, 1),
                                "afstand_tot_route_m": round(r.geometry.distance(line)), "geometry": r.geometry})
          dist = G.graph["dist"]
          for part, sel in (("bovenloop tot Amersfoort", ids[:split]), ("Eem", ids[split:])):
              p = wegen.iloc[sel]
              L = p.length.sum()
              onv_m = p.verhardingstype.isin(["onverhard", "half verhard"])
              voet_m = (p.hoofdverkeersgebruik == "voetgangers") & ~onv_m
              fiets_m = (p.hoofdverkeersgebruik == "fietsers, bromfietsers") & ~onv_m
              km = lambda m: round(p.length[m].sum() / 1000, 1)
              nw = p.length[dist[sel] < 150].sum()
              km_wr = round(p.length[p["wandelroute"].notna()].sum() / 1000, 1) if "wandelroute" in p else 0
              stats.append({"profiel": prof, "route": code, "deel": part, "km": round(L / 1000, 1), "km_wandelroute": km_wr,
                            "km_voetpad": km(voet_m), "km_fietspad": km(fiets_m), "km_onverhard": km(onv_m),
                            "km_weg": km(~(onv_m | voet_m | fiets_m)),
                            "pct_pad_of_onverhard": round(100 * p.length[onv_m | voet_m | fiets_m].sum() / L),
                            "pct_onverhard": round(100 * p.length[onv_m].sum() / L), "pct_binnen_150m_water": round(100 * nw / L)})
          # points to check in the field: crossings with main roads/railways, and longer stretches along roads with mixed traffic
          for _, x in hw_sp[hw_sp.intersects(line)].iterrows():
              for pt in getattr(line.intersection(x.geometry), "geoms", [line.intersection(x.geometry)]):
                  if pt.geom_type != "Point":
                      continue
                  checks.append({"profiel": prof, "route": code, "km": round(line.project(pt) / 1000, 1), "soort": "kruising",
                                 "omschrijving": f"Kruising met {x.wat}{' (' + str(x.naam) + ')' if isinstance(x.naam, str) else ''}: "
                                                 + ("via een onder- of overgang; controleren of die voor wandelaars open is." if "autosnelweg" in x.wat
                                                    else "spoorwegovergang of onderdoorgang; veilig oversteken controleren." if x.wat == "spoorlijn"
                                                    else "veilig oversteken controleren (oversteekplaats, verkeersdrukte)."),
                                 "geometry": pt})
          sub2 = wegen.iloc[ids]
          mixed = sub2[(sub2.hoofdverkeersgebruik == "gemengd verkeer") & sub2.typeweg.isin(["regionale weg", "lokale weg"])]
          if len(mixed):
              for g in getattr(mixed.union_all().buffer(1).buffer(-0.5), "geoms", [mixed.union_all()]):
                  seg = line.intersection(g.buffer(2))
                  L = seg.length
                  if L > 400:
                      nm = ", ".join(sorted({n for n in mixed[mixed.intersects(g.buffer(2))].naam.dropna()}))[:80]
                      c = seg.interpolate(0.5, normalized=True) if seg.geom_type == "LineString" else seg.centroid
                      checks.append({"profiel": prof, "route": code, "km": round(line.project(c) / 1000, 1), "soort": "langs weg",
                                     "omschrijving": f"Circa {L / 1000:.1f} km over een weg met gemengd verkeer{' (' + nm + ')' if nm else ''}: berm, verkeer en alternatief pad controleren.",
                                     "geometry": c})
          print(f"{prof} | {title}: {line.length / 1000:.1f} km (onverhard {km_onv:.1f}, fiets/voetpad {km_pad:.1f}, binnen 150 m van water {100 * near:.0f}%)")

    R = gpd.GeoDataFrame(routes, crs=CRS)
    S = gpd.GeoDataFrame(stop_rows, crs=CRS)
    R.to_file(WORK / "routes.gpkg", layer="routes", driver="GPKG")
    S.to_file(WORK / "routes.gpkg", layer="stopplaatsen_per_route", driver="GPKG")

    C = gpd.GeoDataFrame(checks, crs=CRS)
    # stop-specific notes from data/stopplaatsen.csv
    sk = S[S.let_op.fillna("") != ""] if "let_op" in S else S.iloc[0:0]
    C = pd.concat([C, gpd.GeoDataFrame({"profiel": sk.profiel, "route": sk.route, "km": sk.km_langs_route, "soort": "stop",
                                        "omschrijving": sk.id + " " + sk.naam + ": " + sk.let_op, "geometry": sk.geometry}, crs=CRS)], ignore_index=True)
    C = gpd.GeoDataFrame(C, crs=CRS)
    C["wat"] = C.omschrijving.str.split(":").str[0].str.replace(r" \(.*\)", "", regex=True)
    C = C.assign(k=C.km.round(0)).drop_duplicates(["profiel", "route", "k", "wat"]).drop(columns=["k", "wat"]).sort_values(["profiel", "route", "km"])
    C.to_file(WORK / "routes.gpkg", layer="controlepunten", driver="GPKG")
    C.drop(columns="geometry").to_csv(OUT / "Eemwandeling_controlepunten.csv", index=False)
    st_df = pd.DataFrame(stats)
    st_df.to_csv(OUT / "Eemwandeling_route_vergelijking.csv", index=False)
    print(st_df.to_string(index=False))
    Rw, Sw = R.to_crs(4326), S.to_crs(4326)
    for _, r in Rw.iterrows():
        ss = Sw[(Sw.route == r.route) & (Sw.profiel == r.profiel)]
        fn = OUT / f"Eemwandeling_route_{ {'L': 'Lunterse_Beek', 'V': 'Valkse_Beek', 'H': 'Grift_Heiligenbergerbeek'}[r.route]}_{r.profiel}.gpx"
        write_gpx(fn, f"{r.naam} ({PROFIELEN[r.profiel]['naam']})", r.geometry, [(p, f"{i} {n}", v) for p, i, n, v in zip(ss.geometry, ss.id, ss.naam, ss.verhaal)])


if __name__ == "__main__":
    main()
