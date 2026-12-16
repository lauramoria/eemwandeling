"""Step 01: download open data from PDOK (no account needed).

- BRT TOP10NL (Kadaster, CC BY 4.0) via the OGC API Features service:
  waterways, roads/paths, and the 'zuiveringsinstallatie' functional areas.
- AHN DTM (Rijkswaterstaat, CC0) via WCS, resampled to AHN_RES metres.

Writes GeoJSON/GeoTIFF files to data/raw/. Takes roughly 5-15 minutes.
Run: python scripts/01_download_pdok.py
"""
import json
import time
import requests
from config import RAW, BBOX_WGS84, AHN_BBOX_RD, AHN_RES, PDOK_TOP10NL, PDOK_AHN_WCS

S = requests.Session()
S.headers["User-Agent"] = "eemwandeling-kaart/1.0"


def get_json(url, tries=4):
    for t in range(tries):
        try:
            r = S.get(url, timeout=120)
            r.raise_for_status()
            return r.json()
        except Exception as e:  # network hiccups: retry
            if t == tries - 1:
                raise
            print("  retry:", e)
            time.sleep(3 * (t + 1))


def tiles(n=4):
    x0, y0, x1, y1 = BBOX_WGS84
    for i in range(n):
        for k in range(n):
            yield (x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * k / n,
                   x0 + (x1 - x0) * (i + 1) / n, y0 + (y1 - y0) * (k + 1) / n)


def download(collection, keep, props, outname, n_tiles=4):
    """Page through a TOP10NL collection tile by tile; keep features where keep(properties) is True."""
    seen, feats = set(), []
    for bb in tiles(n_tiles):
        url = f"{PDOK_TOP10NL}{collection}/items?f=json&limit=1000&bbox=" + ",".join(f"{v:.5f}" for v in bb)
        while url:
            j = get_json(url)
            for f in j["features"]:
                p = f["properties"]
                lid = p.get("lokaal_id")
                if lid in seen or not keep(p):
                    continue
                seen.add(lid)
                feats.append({"type": "Feature", "geometry": f["geometry"],
                              "properties": {k: p.get(k) for k in ["lokaal_id"] + props}})
            url = next((l["href"] for l in j.get("links", []) if l.get("rel") == "next"), None)
        print(f"  {collection}: {len(feats)} features kept")
    (RAW / outname).write_text(json.dumps({"type": "FeatureCollection", "features": feats}))


def main():
    named = lambda p: bool(p.get("naamnl") or p.get("naamofficieel") or p.get("hoofdafwatering") == "ja")
    wprops = ["naamnl", "naamofficieel", "breedteklasse", "hoofdafwatering", "typewater", "functie"]
    print("TOP10NL waterways (named or main drainage)")
    download("waterdeel_lijn", named, wprops, "top10nl_waterdeel_lijn.geojson")
    download("waterdeel_vlak", named, wprops, "top10nl_waterdeel_vlak.geojson")

    print("TOP10NL roads and paths (all except motorways, main roads and ferries)")
    walkable = lambda p: not any(s in (p.get("typeweg") or "") for s in ("autosnelweg", "hoofdweg", "veer"))
    download("wegdeel_hartlijn", walkable,
             ["typeweg", "verhardingstype", "hoofdverkeersgebruik", "naam"], "top10nl_wegdeel_hartlijn.geojson")

    print("TOP10NL treatment plants")
    download("functioneel_gebied_vlak", lambda p: p.get("typefunctioneelgebied") == "zuiveringsinstallatie",
             ["typefunctioneelgebied", "naamnl"], "top10nl_zuiveringsinstallatie.geojson")

    print("TOP10NL reference: main roads, railways, place and area names (wider frame)")
    ref = (5.15, 51.92, 5.85, 52.38)
    global BBOX_WGS84
    keep_bbox, BBOX_WGS84 = BBOX_WGS84, ref
    download("wegdeel_hartlijn", lambda p: any(s in (p.get("typeweg") or "") for s in ("autosnelweg", "hoofdweg", "regionale weg")),
             ["typeweg", "naam", "awegnummer", "nwegnummer", "hoogteniveau"], "top10nl_hoofdwegen.geojson")
    download("spoorbaandeel_lijn", lambda p: True, ["typespoorbaan", "vervoerfunctie", "hoogteniveau"], "top10nl_spoor.geojson")
    for c in ("plaats_vlak", "plaats_multivlak", "geografisch_gebied_vlak", "geografisch_gebied_multivlak"):
        download(c, lambda p: bool(p.get("naamnl") or p.get("naamofficieel")),
                 ["naamnl", "naamofficieel", "typegebied", "typegeografischgebied", "aantalinwoners"], f"top10nl_{c}.geojson", n_tiles=3)
    BBOX_WGS84 = keep_bbox

    print("AHN DTM via WCS")
    x0, y0, x1, y1 = AHN_BBOX_RD
    nx, ny = int((x1 - x0) / AHN_RES), int((y1 - y0) / AHN_RES)
    url = (f"{PDOK_AHN_WCS}?SERVICE=WCS&VERSION=2.0.1&REQUEST=GetCoverage&COVERAGEID=dtm_05m"
           f"&FORMAT=image/tiff&SUBSET=x({x0},{x1})&SUBSET=y({y0},{y1})&SCALESIZE=x({nx}),y({ny})")
    r = S.get(url, timeout=600)
    r.raise_for_status()
    (RAW / f"ahn_dtm_{AHN_RES}m_rd.tif").write_bytes(r.content)
    print("  AHN:", len(r.content) // 1_000_000, "MB")


if __name__ == "__main__":
    main()
