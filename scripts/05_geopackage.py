"""Step 05: bundle everything into one GeoPackage for QGIS / QField.

Output: output/Eemwandeling_kaartlagen.gpkg with layers
  routes, stopplaatsen, stopplaatsen_per_route, km_punten, rwzi,
  eem_systeem_lijn, eem_systeem_vlak, waterlopen, wegen_en_paden (within PADEN_BUFFER_M of a route),
  controlepunten, water_en_mensen, hoofdwegen, spoor, namen (TOP10NL places and areas),
  aantekeningen (empty, for notes and photos in the field)
"""
import pandas as pd
import geopandas as gpd
from shapely.geometry import Point
from config import WORK, OUT, CRS, PADEN_BUFFER_M, DATA

GP = OUT / "Eemwandeling_kaartlagen.gpkg"


def main():
    if GP.exists():
        GP.unlink()
    lg, rg = WORK / "lagen.gpkg", WORK / "routes.gpkg"
    R = gpd.read_file(rg, layer="routes")
    S = gpd.read_file(rg, layer="stopplaatsen_per_route")
    R.to_file(GP, layer="routes", driver="GPKG")
    S.to_file(GP, layer="stopplaatsen_per_route", driver="GPKG")
    u = S.drop_duplicates("id").drop(columns=["route", "profiel", "km_langs_route", "afstand_tot_route_m"])
    u["routes"] = u.id.map(S.groupby("id").route.apply(lambda s: ", ".join(sorted(set(s)))))
    u.to_file(GP, layer="stopplaatsen", driver="GPKG")

    gpd.read_file(rg, layer="controlepunten").to_file(GP, layer="controlepunten", driver="GPKG")
    wm = pd.read_csv(DATA / "water_en_mensen.csv")
    gpd.GeoDataFrame(wm, geometry=gpd.points_from_xy(wm.x_rd, wm.y_rd), crs=CRS).to_file(GP, layer="water_en_mensen", driver="GPKG")
    for l in ("hoofdwegen", "spoor", "namen"):
        gpd.read_file(lg, layer=l).to_file(GP, layer=l, driver="GPKG")

    km = [{"route": r.route, "profiel": r.profiel, "km": k, "geometry": r.geometry.interpolate(k * 1000)}
          for _, r in R.iterrows() for k in range(0, int(r.geometry.length // 1000) + 1, 5)]
    gpd.GeoDataFrame(km, crs=CRS).to_file(GP, layer="km_punten", driver="GPKG")

    rz = gpd.read_file(lg, layer="rwzi")
    rp = rz.copy(); rp["geometry"] = rz.geometry.representative_point()
    rp.to_file(GP, layer="rwzi", driver="GPKG")
    for l in ("eem_systeem_lijn", "eem_systeem_vlak"):
        gpd.read_file(lg, layer=l).to_file(GP, layer=l, driver="GPKG")
    w = gpd.read_file(lg, layer="water")
    w[w.soort == "lijn"].to_file(GP, layer="waterlopen_lijn", driver="GPKG")
    w[w.soort == "vlak"].to_file(GP, layer="waterlopen_vlak", driver="GPKG")

    from config import NETWERK
    wegen = gpd.read_file(lg, layer=NETWERK, mask=R.buffer(PADEN_BUFFER_M).union_all() if PADEN_BUFFER_M else None)
    wegen["soort_pad"] = "weg"
    wegen.loc[wegen.hoofdverkeersgebruik == "fietsers, bromfietsers", "soort_pad"] = "fietspad"
    wegen.loc[wegen.hoofdverkeersgebruik == "voetgangers", "soort_pad"] = "voetpad"
    wegen.loc[wegen.verhardingstype.isin(["onverhard", "half verhard"]), "soort_pad"] = "onverhard pad"
    # sidewalks: OSM footways that run alongside a street (>= 70 % within 14 m of a road) are 'stoep';
    # they stay in the routing network but are not drawn as separate paths on the map
    if "highway" in wegen:
        roads = wegen[wegen.highway.isin(["residential", "living_street", "service", "unclassified", "tertiary",
                                          "secondary", "primary", "tertiary_link", "secondary_link", "primary_link"])]
        rb = roads.buffer(14).union_all()
        fw = wegen.highway.isin(["footway", "path", "cycleway", "pedestrian"]) & (wegen.verhardingstype == "verhard")
        share = wegen[fw].geometry.intersection(rb).length / wegen[fw].length.clip(lower=0.1)
        wegen.loc[share[share >= 0.7].index, "soort_pad"] = wegen.loc[share[share >= 0.7].index, "soort_pad"].map(
            {"voetpad": "stoep", "fietspad": "fietspad langs weg"}).fillna("stoep")
        print(wegen.assign(km=wegen.length / 1000).groupby("soort_pad").km.sum().round(0))
    wegen.to_file(GP, layer="wegen_en_paden", driver="GPKG")

    # marked walking routes (Klompenpaden, streekpaden, LAW) from OSM, and the BGT check of the routes
    import pyogrio
    if "wandelroutes" in pyogrio.list_layers(lg)[:, 0]:
        gpd.read_file(lg, layer="wandelroutes").to_file(GP, layer="wandelroutes", driver="GPKG")
    if "route_bgt" in pyogrio.list_layers(rg)[:, 0]:
        gpd.read_file(rg, layer="route_bgt").to_file(GP, layer="route_bgt", driver="GPKG")

    # empty notes layer (one dummy row is written and removed, so the schema is fixed)
    a = gpd.GeoDataFrame([{"titel": "", "notitie": "", "categorie": "", "foto": "", "auteur": "",
                           "datum": pd.Timestamp("2026-01-01"), "geometry": Point(155000, 465000)}], crs=CRS)
    a.iloc[0:0].to_file(GP, layer="aantekeningen", driver="GPKG", geometry_type="Point")
    print("->", GP, f"({GP.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
