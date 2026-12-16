"""Step 02b: walking network and marked walking routes from OpenStreetMap.

TOP10NL misses many small paths (field paths, Klompenpaden over farmyards, paths through parks).
OpenStreetMap has them, so the routes are now calculated over the OSM network. Each OSM way is
translated to the same attributes the TOP10NL roads have (typeweg, hoofdverkeersgebruik,
verhardingstype), so step 03 works unchanged. Afterwards step 03c checks the result against the BGT.

Download (see README, done in a browser because Overpass needs no key):
  data/raw/osm/eem_osm_paden.json        all highways within 1.5 km of the routes, via Overpass `convert`
  data/raw/osm/eem_osm_wandelroutes.json hiking route relations (network lwn/rwn/nwn), `out geom`

Outputs: work/lagen.gpkg layers wegen_osm and wandelroutes
Licence: OpenStreetMap contributors, ODbL.
"""
import json
from collections import Counter
import geopandas as gpd
import pandas as pd
from shapely.geometry import LineString
from config import ROOT, WORK, CRS

RAW = ROOT / "data" / "raw" / "osm"
EXCL = {"motorway", "motorway_link", "trunk", "trunk_link", "raceway", "services", "construction", "proposed", "platform"}
UNPAVED = {"unpaved", "dirt", "ground", "grass", "sand", "earth", "mud", "woodchips", "grass_paver", "pebblestone"}
HALF = {"gravel", "fine_gravel", "compacted", "shells"}


def classify(t):
    hw, s, tt = t.get("highway", ""), t.get("surface", ""), t.get("tracktype", "")
    typeweg = {"primary": "regionale weg", "primary_link": "regionale weg", "secondary": "regionale weg",
               "secondary_link": "regionale weg", "tertiary": "lokale weg", "tertiary_link": "lokale weg",
               "unclassified": "lokale weg", "road": "lokale weg", "residential": "straat", "living_street": "straat",
               "service": "straat", "pedestrian": "straat"}.get(hw, "overig")
    if hw == "cycleway" or (hw == "path" and t.get("bicycle") == "designated" and t.get("foot") != "designated"):
        gebruik = "fietsers, bromfietsers"
    elif hw in ("footway", "pedestrian", "steps", "path", "bridleway"):
        gebruik = "voetgangers"
    elif hw == "busway":
        gebruik = "busverkeer"
    else:
        gebruik = "gemengd verkeer"
    if s in UNPAVED:
        verh = "onverhard"
    elif s in HALF:
        verh = "half verhard"
    elif s:
        verh = "verhard"
    elif hw == "track":
        verh = "verhard" if tt == "grade1" else "onverhard"
    elif hw in ("path", "bridleway"):
        verh = "onverhard"
    else:
        verh = "verhard"
    return typeweg, gebruik, verh


def main():
    ways = json.load(open(RAW / "eem_osm_paden.json", encoding="utf-8"))["elements"]
    ways = [w for w in ways if w["tags"].get("highway") not in EXCL
            and w["tags"].get("foot") != "no"
            and not (w["tags"].get("access") in ("private", "no") and w["tags"].get("foot") not in ("yes", "designated", "permissive"))
            and len(w["geometry"]["coordinates"]) > 1]
    # OSM ways meet at shared nodes that can lie mid-way: split every way at coordinates used more than once
    rnd = lambda c: (round(c[0], 7), round(c[1], 7))
    use = Counter(rnd(c) for w in ways for c in w["geometry"]["coordinates"])

    # hiking-route membership (Klompenpaden, Grebbeliniepad, LAW-routes)
    routes, member = [], {}
    rf = RAW / "eem_osm_wandelroutes.json"
    if rf.exists():
        for r in json.load(open(rf, encoding="utf-8"))["elements"]:
            t = r.get("tags", {})
            op = t.get("operator", "")
            soort = "Klompenpad" if "Klompenpaden" in op else {"lwn": "lokale wandelroute", "rwn": "streekpad",
                                                                "nwn": "LAW-route"}.get(t.get("network"), "wandelroute")
            for m in r.get("members", []):
                if m.get("type") == "way" and "geometry" in m:
                    member.setdefault(m["ref"], set()).add(t.get("name", ""))
                    routes.append({"naam": t.get("name", ""), "soort": soort, "beheerder": op, "osm_relatie": r["id"],
                                   "geometry": LineString([(p["lon"], p["lat"]) for p in m["geometry"]])})

    rows = []
    for w in ways:
        cs = w["geometry"]["coordinates"]
        t = w["tags"]
        typeweg, gebruik, verh = classify(t)
        cut = [0] + [i for i in range(1, len(cs) - 1) if use[rnd(cs[i])] > 1] + [len(cs) - 1]
        for a, b in zip(cut[:-1], cut[1:]):
            rows.append({"osm_id": w["id"], "highway": t.get("highway"), "surface": t.get("surface") or None,
                         "naam": t.get("name") or None, "typeweg": typeweg, "hoofdverkeersgebruik": gebruik,
                         "verhardingstype": verh, "wandelroute": "; ".join(sorted(member.get(w["id"], []))) or None,
                         "geometry": LineString(cs[a:b + 1])})
    W = gpd.GeoDataFrame(rows, crs=4326).to_crs(CRS)
    W.to_file(WORK / "lagen.gpkg", layer="wegen_osm", driver="GPKG")
    print(f"wegen_osm: {len(W)} segments, {W.length.sum() / 1000:.0f} km; on a marked walking route: "
          f"{W[W.wandelroute.notna()].length.sum() / 1000:.0f} km")
    print(W.assign(km=W.length / 1000).groupby(["hoofdverkeersgebruik", "verhardingstype"]).km.sum().round(0))
    if routes:
        R = gpd.GeoDataFrame(routes, crs=4326).to_crs(CRS)
        R = R.dissolve(by=["naam", "soort", "beheerder", "osm_relatie"], as_index=False)
        R.to_file(WORK / "lagen.gpkg", layer="wandelroutes", driver="GPKG")
        print(R.groupby("soort").size())


if __name__ == "__main__":
    main()
