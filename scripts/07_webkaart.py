"""Step 07 (optional): data for the interactive web map in web/ (open web/index.html via a local web server,
e.g. `python -m http.server -d web`, then http://localhost:8000).

Outputs: web/data.json, web/top10.json (roads and paths, WGS84, simplified) and web/relief.webp (valley-only elevation in Web Mercator)
"""
import json
import pyogrio
import numpy as np
import pandas as pd
import geopandas as gpd
import rasterio
from rasterio.warp import calculate_default_transform, reproject, Resampling
from pyproj import Transformer
from PIL import Image
from shapely.ops import linemerge
from shapely.geometry import LineString
from config import OUT, ROOT, WORK

WEB = ROOT / "web"
WEB.mkdir(exist_ok=True)
GP = OUT / "Eemwandeling_kaartlagen.gpkg"


def gj(gdf, tol, cols):
    g = gdf.copy()
    g["geometry"] = g.geometry.simplify(tol)
    g = g[~g.geometry.is_empty].to_crs(4326)
    return json.loads(g[cols + ["geometry"]].to_json(drop_id=True))


def rnd(o, nd=5):
    if isinstance(o, float):
        return round(o, nd)
    if isinstance(o, list):
        return [rnd(x, nd) for x in o]
    if isinstance(o, dict):
        return {k: rnd(v, nd) for k, v in o.items()}
    return o


def main():
    R = gpd.read_file(GP, layer="routes")
    S = gpd.read_file(GP, layer="stopplaatsen_per_route")
    U = gpd.read_file(GP, layer="stopplaatsen")
    paden = gpd.read_file(GP, layer="wegen_en_paden")
    water = pd.concat([gpd.read_file(GP, layer="waterlopen_lijn")])
    named = water[water.naam.notna()].dissolve(by="naam", as_index=False)
    prof = pd.read_csv(OUT / "Eemwandeling_lengteprofielen.csv")
    vgl = pd.read_csv(OUT / "Eemwandeling_route_vergelijking.csv")
    lbl = gpd.read_file(GP, layer="eem_systeem_lijn")
    lbl = lbl[~lbl.naam.isin(["Eemnesservaart"])]
    lbl["geometry"] = [max(getattr(g, "geoms", [g]), key=lambda x: x.length).interpolate(0.5, normalized=True) for g in lbl.geometry]

    # curved water labels: longest merged part of each named line, simplified and read west to east

    def chaikin(cs, n=2):
        for _ in range(n):
            cs = [cs[0]] + [p for a, b in zip(cs[:-1], cs[1:]) for p in ((.75 * a[0] + .25 * b[0], .75 * a[1] + .25 * b[1]), (.25 * a[0] + .75 * b[0], .25 * a[1] + .75 * b[1]))] + [cs[-1]]
        return cs

    # the Eem is only a polygon in TOP10NL: build a centre line from its pieces, ordered along the Eem walk
    ev = gpd.read_file(WORK / "lagen.gpkg", layer="water")
    ev = ev[ev.naam.eq("Eem")].explode(index_parts=False)
    ev = ev[ev.area > 2000]
    e_walk = gpd.read_file(WORK / "routes.gpkg", layer="routes").query("route == 'H' and profiel == 'water'").geometry.iloc[0]
    pts = sorted(((e_walk.project(p), p) for p in ev.geometry.representative_point()), key=lambda t: t[0])
    wl = gpd.GeoDataFrame({"naam": ["Eem"]}, geometry=[LineString([(p.x, p.y) for _, p in pts])], crs=28992)
    kl = gpd.read_file(GP, layer="eem_systeem_lijn")[["naam", "geometry"]]
    kl = kl[~kl.naam.isin(["Eemnesservaart"])]
    ev_all = gpd.read_file(WORK / "lagen.gpkg", layer="water")
    beeklabels = []
    for naam, grp in pd.concat([kl, wl]).groupby("naam"):
        from shapely import set_precision
        m = linemerge([q for q in (set_precision(g, 10) for g in grp.geometry.explode(index_parts=False)) if not q.is_empty and q.geom_type == "LineString"])
        if m.geom_type == "MultiLineString":  # bridge small gaps (culverts, bridges) up to 60 m
            from shapely.ops import unary_union
            parts = sorted(m.geoms, key=lambda x: -x.length)
            main_ = parts[0]
            for p_ in parts[1:]:
                for a, b in ((main_.coords[-1], p_.coords[0]), (main_.coords[-1], p_.coords[-1]), (main_.coords[0], p_.coords[-1]), (main_.coords[0], p_.coords[0])):
                    if LineString([a, b]).length < 60:
                        mm = linemerge([main_, p_, LineString([a, b])])
                        if mm.geom_type == "LineString":
                            main_ = mm
                            break
            m = main_
        part = max(getattr(m, "geoms", [m]), key=lambda x: x.length)
        if part.length < 1500:  # mostly mapped as polygons: order all pieces of this water along its main axis
            allw = ev_all[ev_all.naam.eq(naam)]
            pts = np.array([[p.x, p.y] for p in allw.geometry.representative_point()] + list(part.coords))
            ctr = pts.mean(axis=0)
            ax = np.linalg.svd(pts - ctr)[2][0]
            order = np.argsort((pts - ctr) @ ax)
            srt = pts[order]
            # thin to one point per 300 m along the axis
            keep, last = [], None
            for q in srt:
                if last is None or np.hypot(*(q - last)) > 300:
                    keep.append(q); last = q
            if len(keep) >= 2:
                part = LineString(keep)
        part = part.simplify(120)
        cs = list(part.coords)
        if cs[-1][0] < cs[0][0]:
            cs = cs[::-1]
        line = gpd.GeoSeries([LineString(chaikin(cs))], crs=28992).to_crs(4326).iloc[0]
        beeklabels.append([naam, [[round(y, 5), round(x, 5)] for x, y in line.coords]])
    landschap = pd.read_csv(ROOT / "data" / "landschapsnamen.csv")

    d = {
        "routes": gj(R, 4, ["route", "profiel", "naam", "km"]),
        "stops": gj(U, 1, ["id", "naam", "categorie", "verhaal", "goed", "speelt", "let_op", "routes", "positie", "bron"]),
        "stopkm": S[["id", "route", "profiel", "km_langs_route", "afstand_tot_route_m"]].to_dict("records"),
        "rwzi": gj(gpd.read_file(GP, layer="rwzi"), 1, ["naam", "eem_systeem", "toelichting"]),
        "kern_l": gj(gpd.read_file(GP, layer="eem_systeem_lijn"), 6, ["naam"]),
        "kern_v": gj(gpd.read_file(GP, layer="eem_systeem_vlak"), 6, ["naam"]),
        "water": gj(named, 12, ["naam"]),
        "paden": rnd(gj(paden[paden.soort_pad != "weg"].assign(soort_pad=lambda x: x.soort_pad.replace({"stoep": "voetpad", "fietspad langs weg": "fietspad"})).dissolve(by="soort_pad", as_index=False), 5, ["soort_pad"]), 4),
        "wegen": rnd(gj(paden[(paden.soort_pad == "weg") & paden.typeweg.isin(["regionale weg", "lokale weg", "straat"])]
                        .dissolve(by="typeweg", as_index=False), 8, ["typeweg"]), 4),
        "labels": [[r.naam, r.geometry.y, r.geometry.x] for _, r in lbl.to_crs(4326).iterrows()],
        "beeklabels": beeklabels,
        "route_bgt": gj(gpd.read_file(WORK / "routes.gpkg", layer="route_bgt"), 3, ["profiel", "route", "soort", "km_van", "km_tot"])
                     if "route_bgt" in pyogrio.list_layers(WORK / "routes.gpkg")[:, 0] else {"type": "FeatureCollection", "features": []},
        "wandelroutes": gj(gpd.read_file(GP, layer="wandelroutes").assign(geometry=lambda x: x.simplify(4)), 5, ["naam", "soort"]),
        "landschap": landschap[["naam", "lat", "lon", "grootte"]].values.tolist(),
        "profiel": {f"{r}_{p}": g[["km", "maaiveld_m_nap"]].values[::2].tolist() for (r, p), g in prof.groupby(["route", "profiel"])},
        "vergelijking": vgl.to_dict("records"),
        "beschrijving": pd.read_csv(ROOT / "data" / "route_beschrijving.csv").to_dict("records"),
        "bronnen": pd.read_csv(ROOT / "data" / "bronnen.csv", dtype=str).fillna("").to_dict("records"),
        "controle": gj(gpd.read_file(GP, layer="controlepunten"), 1, ["profiel", "route", "km", "soort", "omschrijving"]),
        "watermensen": gj(gpd.read_file(GP, layer="water_en_mensen"), 1, ["naam", "soort", "toelichting", "adres", "bron"]),
        "namen": [[r.naam, r.type, round(r.geometry.y, 4), round(r.geometry.x, 4)] for _, r in gpd.read_file(GP, layer="namen").to_crs(4326).iterrows()
                  if r.type in ("woonkern", "deelkern", "buurtschap", "gehucht", "polder", "heuvel, berg", "heidegebied")],
    }

    # valley-only relief to Web Mercator
    src = rasterio.open(OUT / "Eemwandeling_hoogte_beekdal_RD.tif")
    tr, w, h = calculate_default_transform(src.crs, "EPSG:3857", src.width, src.height, *src.bounds)
    out = np.zeros((4, h, w), dtype="uint8")
    for b in range(4):
        reproject(src.read(b + 1), out[b], src_transform=src.transform, src_crs=src.crs, dst_transform=tr,
                  dst_crs="EPSG:3857", resampling=Resampling.bilinear)
    Image.fromarray(np.moveaxis(out, 0, -1), "RGBA").save(WEB / "relief.webp", quality=88, method=4)
    t = Transformer.from_crs(3857, 4326, always_xy=True)
    x0, y1 = tr * (0, 0); x1, y0 = tr * (w, h)
    (lo0, la0), (lo1, la1) = t.transform(x0, y0), t.transform(x1, y1)
    d["bounds"] = [[la0, lo0], [la1, lo1]]
    top10 = {k: d.pop(k) for k in ("paden", "wegen")}   # loaded after the map is drawn
    hw = gpd.read_file(GP, layer="hoofdwegen").dissolve(by="typeweg", as_index=False)
    sp = gpd.read_file(GP, layer="spoor"); sp["s"] = 1
    top10["hoofdwegen"] = rnd(gj(hw, 15, ["typeweg"]), 4)
    top10["spoor"] = rnd(gj(sp.dissolve(by="s", as_index=False), 15, []), 4)
    (WEB / "top10.json").write_text(json.dumps(top10, separators=(",", ":")), encoding="utf-8")
    (WEB / "data.json").write_text(json.dumps(rnd(d), separators=(",", ":")), encoding="utf-8")
    print("web/data.json", round((WEB / "data.json").stat().st_size / 1e6, 2), "MB; top10", round((WEB / "top10.json").stat().st_size / 1e6, 2), "MB; relief", round((WEB / "relief.webp").stat().st_size / 1e6, 2), "MB")


if __name__ == "__main__":
    main()
