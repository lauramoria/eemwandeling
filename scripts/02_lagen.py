"""Step 02: build the base layers in RD New (EPSG:28992).

Inputs : data/raw/*.geojson, data/rwzi_namen.csv
Output : work/lagen.gpkg with layers water, eem_systeem_lijn, eem_systeem_vlak, rwzi, wegen
"""
import geopandas as gpd
import pandas as pd
from config import RAW, DATA, WORK, CRS, EEM_SYSTEEM


def read(name):
    return gpd.read_file(RAW / name).to_crs(CRS)


def main():
    lijn, vlak = read("top10nl_waterdeel_lijn.geojson"), read("top10nl_waterdeel_vlak.geojson")
    lijn["soort"], vlak["soort"] = "lijn", "vlak"
    water = pd.concat([lijn, vlak], ignore_index=True)
    water["naam"] = water["naamnl"].fillna(water["naamofficieel"])
    water["eem_systeem"] = water["naam"].map(EEM_SYSTEEM)
    water = gpd.GeoDataFrame(water, crs=CRS)

    kern = water[water.eem_systeem.notna()].explode(index_parts=False)
    is_line = kern.geometry.geom_type.str.contains("Line")
    kl = kern[is_line].dissolve(by="eem_systeem", as_index=False)[["eem_systeem", "geometry"]].rename(columns={"eem_systeem": "naam"})
    kv = kern[~is_line].dissolve(by="eem_systeem", as_index=False)[["eem_systeem", "geometry"]].rename(columns={"eem_systeem": "naam"})

    # Treatment plants: TOP10NL gives only the type; names come from data/rwzi_namen.csv (matched within 1.5 km)
    rz = read("top10nl_zuiveringsinstallatie.geojson")
    names = pd.read_csv(DATA / "rwzi_namen.csv")
    c = rz.geometry.centroid
    out = []
    for geom, cx, cy in zip(rz.geometry, c.x, c.y):
        d = ((names.x_rd - cx) ** 2 + (names.y_rd - cy) ** 2) ** 0.5
        i = d.idxmin()
        if d[i] < 1500:
            r = names.loc[i]
            out.append({"naam": r.naam, "eem_systeem": r.eem_systeem == "ja", "toelichting": r.toelichting, "geometry": geom})
        else:
            out.append({"naam": "zuiveringsinstallatie (buiten Eem-systeem of onbekend)", "eem_systeem": False,
                        "toelichting": "Niet in de rwzi-lijst; functie niet gecontroleerd.", "geometry": geom})
    rz = gpd.GeoDataFrame(out, crs=CRS)
    named = rz[rz.eem_systeem].dissolve(by="naam", as_index=False, aggfunc="first")
    rz = gpd.GeoDataFrame(pd.concat([named, rz[~rz.eem_systeem]], ignore_index=True), crs=CRS)
    rz["bron"] = "TOP10NL functioneel gebied 'zuiveringsinstallatie'; naam via data/rwzi_namen.csv"

    wegen = read("top10nl_wegdeel_hartlijn.geojson")
    wegen = wegen[wegen.geometry.geom_type.isin(["LineString", "MultiLineString"])]

    # reference layers: main roads, railways, names of places and areas
    hw = read("top10nl_hoofdwegen.geojson")
    sp = read("top10nl_spoor.geojson")
    names = []
    for fn, soort, tcol in (("top10nl_plaats_vlak.geojson", "plaats", "typegebied"), ("top10nl_plaats_multivlak.geojson", "plaats", "typegebied"),
                            ("top10nl_geografisch_gebied_vlak.geojson", "gebied", "typegeografischgebied"),
                            ("top10nl_geografisch_gebied_multivlak.geojson", "gebied", "typegeografischgebied")):
        if (RAW / fn).exists():
            g = read(fn)
            g["geometry"] = g.geometry.representative_point()
            g["naam"] = g["naamnl"].fillna(g.get("naamofficieel"))
            g["soort"], g["type"] = soort, g[tcol]
            names.append(g[["naam", "soort", "type", "aantalinwoners", "geometry"]] if "aantalinwoners" in g else g[["naam", "soort", "type", "geometry"]])
    namen = gpd.GeoDataFrame(pd.concat(names, ignore_index=True), crs=CRS).drop_duplicates(["naam", "type"])

    gp = WORK / "lagen.gpkg"
    hw.to_file(gp, layer="hoofdwegen", driver="GPKG")
    sp.to_file(gp, layer="spoor", driver="GPKG")
    namen.to_file(gp, layer="namen", driver="GPKG")
    water.drop(columns=["naamnl", "naamofficieel"]).to_file(gp, layer="water", driver="GPKG")
    kl.to_file(gp, layer="eem_systeem_lijn", driver="GPKG")
    kv.to_file(gp, layer="eem_systeem_vlak", driver="GPKG")
    rz.to_file(gp, layer="rwzi", driver="GPKG")
    wegen.to_file(gp, layer="wegen", driver="GPKG")
    print(f"water {len(water)}, Eem-systeem {len(kl)}+{len(kv)}, rwzi {len(rz)}, wegen {len(wegen)} -> {gp}")


if __name__ == "__main__":
    main()
