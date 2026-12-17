"""Step 03c: check every metre of the routes against the BGT (Basisregistratie Grootschalige Topografie).

The BGT is the most precise map of the Netherlands (scale about 1:500-1:5000), kept by municipalities,
provinces and water boards. Its road parts (wegdeel) are polygons, not lines, so they cannot be routed
over directly; the routes run over the OSM network (step 03) and are then checked here: every 10 m the
route point is matched to the BGT road part it lies in, which gives its function (voetpad, fietspad,
rijbaan, ...) and surface (onverhard, half verhard, open/gesloten verharding).

Download: when data/raw/bgt/eem_bgt_wegdeel.json is missing, this script fetches it from the PDOK OGC API
(no key): collection wegdeel, tiles of 0.006 degrees within 40 m of the routes, only current objects (without
eind_registratie). The download date is written to data/raw/bgt/eem_bgt_wegdeel.txt. Delete the json to fetch
it again, for example after the routes have changed.

Run order: 03 -> 03c -> 04 -> 05 -> 07 -> 08 (step 03 rewrites the comparison table, so 03c must follow it).

Outputs: work/routes.gpkg layer route_bgt; the km_* columns of output/Eemwandeling_route_vergelijking.csv
are replaced by BGT figures (OSM figures kept as osm_km_*).
"""
import datetime
import json
import time
import numpy as np
import requests
import pandas as pd
import geopandas as gpd
from shapely.geometry import LineString, box
from config import ROOT, WORK, OUT, CRS

STEP = 10
BGT_FILE = ROOT / "data" / "raw" / "bgt" / "eem_bgt_wegdeel.json"
BGT_URL = "https://api.pdok.nl/lv/bgt/ogc/v1/collections/wegdeel/items"
TILE_DEG = 0.006
BUFFER_M = 40


def download_bgt(routes):
    """Fetch current BGT road parts within BUFFER_M of the routes from PDOK and save them as GeoJSON."""
    area = routes.buffer(BUFFER_M).union_all()
    area_wgs = gpd.GeoSeries([area], crs=CRS).to_crs(4326).iloc[0]
    x0, y0, x1, y1 = area_wgs.bounds
    tiles = [(x, y) for x in np.arange(x0, x1, TILE_DEG) for y in np.arange(y0, y1, TILE_DEG)]
    tiles = [(x, y) for x, y in tiles if area_wgs.intersects(box(x, y, x + TILE_DEG, y + TILE_DEG))]
    print(f"BGT: downloading {len(tiles)} tiles from PDOK (this takes a few minutes)")
    session = requests.Session()
    session.headers["User-Agent"] = "eemwandeling-kaart/1.0"
    seen, feats = set(), []
    for i, (x, y) in enumerate(tiles):
        url = f"{BGT_URL}?f=json&limit=1000&bbox={x:.6f},{y:.6f},{x + TILE_DEG:.6f},{y + TILE_DEG:.6f}"
        while url:
            for attempt in range(4):
                try:
                    r = session.get(url, timeout=120)
                    r.raise_for_status()
                    j = r.json()
                    break
                except Exception as e:  # network hiccups: retry
                    if attempt == 3:
                        raise
                    print("  retry:", e)
                    time.sleep(3 * (attempt + 1))
            for f in j["features"]:
                p = f["properties"]
                if p.get("eind_registratie") or p.get("lokaal_id") in seen:
                    continue
                seen.add(p.get("lokaal_id"))
                feats.append({"type": "Feature", "geometry": f["geometry"],
                              "properties": {"lokaal_id": p.get("lokaal_id"), "functie": p.get("functie"),
                                             "fv": p.get("fysiek_voorkomen")}})
            url = next((l["href"] for l in j.get("links", []) if l.get("rel") == "next"), None)
        if (i + 1) % 25 == 0:
            print(f"  {i + 1}/{len(tiles)} tiles, {len(feats)} road parts")
    BGT_FILE.parent.mkdir(parents=True, exist_ok=True)
    BGT_FILE.write_text(json.dumps({"type": "FeatureCollection", "features": feats}), encoding="utf-8")
    BGT_FILE.with_suffix(".txt").write_text(
        f"PDOK BGT wegdeel (CC0 1.0), downloaded {datetime.date.today().isoformat()}, {len(feats)} road parts\n",
        encoding="utf-8")
    print(f"  {len(feats)} road parts -> {BGT_FILE}")


def soort(functie, fv):
    f = (functie or "").lower()
    onv = fv in ("onverhard", "half verhard")
    if f.startswith("voetpad") or f == "voetgangersgebied":
        return "onverhard pad" if onv else "voetpad"
    if f == "ruiterpad":
        return "onverhard pad"
    if f.startswith("fietspad"):
        return "onverhard pad" if onv else "fietspad"
    if f == "":
        return "geen BGT-weg"
    return "onverharde weg" if onv else "weg"


def main():
    R = gpd.read_file(WORK / "routes.gpkg", layer="routes")
    S = gpd.read_file(WORK / "routes.gpkg", layer="stopplaatsen_per_route")
    if not BGT_FILE.exists():
        download_bgt(R.geometry)
    B = gpd.read_file(BGT_FILE).to_crs(CRS)
    B = B[B.geometry.notna() & ~B.geometry.is_empty]
    B["soort"] = [soort(f, v) for f, v in zip(B.functie, B.fv)]
    rank = {"voetpad": 0, "onverhard pad": 0, "fietspad": 1, "onverharde weg": 2, "weg": 3}
    B["rk"] = B.soort.map(rank).fillna(4)
    segs, stats = [], []
    for _, r in R.iterrows():
        d = np.arange(0, r.geometry.length, STEP)
        P = gpd.GeoDataFrame({"d": d}, geometry=[r.geometry.interpolate(x) for x in d], crs=CRS)
        J = gpd.sjoin(P, B[["soort", "functie", "fv", "rk", "geometry"]], how="left", predicate="within")
        # on a bridge or crossing a point can be in two parts: take the most path-like one
        J = J.sort_values(["d", "rk"]).drop_duplicates("d")
        J["soort"] = J.soort.fillna("geen BGT-weg")
        # runs of equal type become segments
        run = (J.soort != J.soort.shift()).cumsum()
        for _, g in J.groupby(run):
            a, b = g.d.iloc[0], min(g.d.iloc[-1] + STEP, r.geometry.length)
            from shapely.ops import substring
            segs.append({"profiel": r.profiel, "route": r.route, "soort": g.soort.iloc[0],
                         "bgt_functie": g.functie.iloc[0] if isinstance(g.functie.iloc[0], str) else None,
                         "km_van": round(a / 1000, 2), "km_tot": round(b / 1000, 2),
                         "geometry": substring(r.geometry, a, b)})
        e01 = S[(S.route == r.route) & (S.profiel == r.profiel) & (S.id == "E01")].km_langs_route.iloc[0] * 1000
        for deel, m in (("bovenloop tot Amersfoort", J.d < e01), ("Eem", J.d >= e01)):
            c = J[m].soort.value_counts() * STEP / 1000
            stats.append({"profiel": r.profiel, "route": r.route, "deel": deel,
                          **{f"bgt_{k}": round(c.get(k, 0), 1) for k in ["voetpad", "fietspad", "onverhard pad", "onverharde weg", "weg", "geen BGT-weg"]}})
    G = gpd.GeoDataFrame(segs, crs=CRS)
    G.to_file(WORK / "routes.gpkg", layer="route_bgt", driver="GPKG")
    st = pd.DataFrame(stats)
    V = pd.read_csv(OUT / "Eemwandeling_route_vergelijking.csv")
    V = V.rename(columns={c: "osm_" + c for c in ["km_voetpad", "km_fietspad", "km_onverhard", "km_weg"]})
    V = V.drop(columns=[c for c in V.columns if c.startswith("bgt_")]).merge(st, on=["profiel", "route", "deel"])
    # figures used on the map and in the document: BGT. Paths that are not in the BGT as road part
    # (field and forest paths) are counted as unpaved path.
    V["km_voetpad"] = V.bgt_voetpad
    V["km_fietspad"] = V.bgt_fietspad
    V["km_onverhard"] = (V["bgt_onverhard pad"] + V["bgt_onverharde weg"] + V["bgt_geen BGT-weg"]).round(1)
    V["km_weg"] = V.bgt_weg
    V.to_csv(OUT / "Eemwandeling_route_vergelijking.csv", index=False)
    print(V[["profiel", "route", "deel", "km", "km_voetpad", "km_fietspad", "km_onverhard", "km_weg", "bgt_geen BGT-weg",
             "osm_km_onverhard", "osm_km_weg"]].to_string(index=False))


if __name__ == "__main__":
    main()
