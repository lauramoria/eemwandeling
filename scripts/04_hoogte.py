"""Step 04: elevation layers and longitudinal profiles.

- Fills small gaps in the AHN DTM (water surfaces have no data).
- Colour relief with hillshade, strongest within CORRIDOR_M of the Eem-system waterways
  (the valley floor), lighter elsewhere (OUTSIDE_OPACITY; Utrechtse Heuvelrug, Veluwe).
- Profile of the ground level along each route (lower quartile in a 125 m window, to skip dikes/bridges).

Outputs: output/Eemwandeling_AHN_hoogte_25m_RD.tif (float, m NAP),
         output/Eemwandeling_hoogte_beekdal_RD.tif (RGBA), output/Eemwandeling_lengteprofielen.csv
"""
import numpy as np
import pandas as pd
import geopandas as gpd
import rasterio
from rasterio.fill import fillnodata
from rasterio.features import rasterize
from scipy.ndimage import gaussian_filter
from config import RAW, WORK, OUT, AHN_RES, CORRIDOR_M, OUTSIDE_OPACITY

# colour ramp tuned to the valley: m NAP -> RGB
RAMP = [(-4.5, (30, 78, 130)), (-2.0, (70, 135, 185)), (-0.5, (120, 185, 200)), (0.5, (150, 205, 170)),
        (2.0, (190, 225, 150)), (4.0, (235, 235, 140)), (6.0, (250, 205, 105)), (8.0, (240, 160, 80)),
        (10.0, (225, 115, 70)), (13.0, (190, 80, 70)), (18.0, (150, 75, 80)), (35.0, (125, 95, 105))]


def main():
    src = rasterio.open(RAW / f"ahn_dtm_{AHN_RES}m_rd.tif")
    z = src.read(1).astype("float32")
    bad = (z > 1e30) | (z < -50)
    z = fillnodata(np.where(bad, 0, z), mask=(~bad).astype("uint8"), max_search_distance=400, smoothing_iterations=2)
    prof = src.profile.copy()
    prof.update(dtype="float32", nodata=-9999, compress="deflate")
    with rasterio.open(OUT / "Eemwandeling_AHN_hoogte_25m_RD.tif", "w", **prof) as d:
        d.write(z, 1)

    # hillshade
    zs = gaussian_filter(z, 1.0)
    gy, gx = np.gradient(zs, AHN_RES)
    slope = np.arctan(4.0 * np.hypot(gx, gy))
    aspect = np.arctan2(-gx, gy)
    alt, az = np.radians(40), np.radians(315)
    hs = np.clip(np.sin(alt) * np.cos(slope) + np.cos(alt) * np.sin(slope) * np.cos(az - aspect), 0, 1)
    shade = np.clip(1 + 1.1 * (hs - np.sin(alt)), 0.45, 1.2)
    xs = np.array([r[0] for r in RAMP]); cs = np.array([r[1] for r in RAMP], dtype="float32")
    rgb = np.stack([np.interp(z, xs, cs[:, i]) for i in range(3)], -1) * shade[..., None]

    # corridor mask: within CORRIDOR_M of the Eem-system (soft edge)
    gp = WORK / "lagen.gpkg"
    water = pd.concat([gpd.read_file(gp, layer="eem_systeem_lijn"), gpd.read_file(gp, layer="eem_systeem_vlak")])
    water = water[~water.naam.isin(["Eemmeer", "Eemnesservaart"])]
    m = rasterize([(g, 1) for g in water.buffer(CORRIDOR_M).geometry], out_shape=z.shape, transform=src.transform, fill=0)
    inside = np.clip(gaussian_filter(m.astype("float32"), 3) * 1.2, 0, 1)
    alpha = (OUTSIDE_OPACITY + (1 - OUTSIDE_OPACITY) * inside) * 235
    with rasterio.open(OUT / "Eemwandeling_hoogte_beekdal_RD.tif", "w", driver="GTiff", height=z.shape[0], width=z.shape[1],
                       count=4, dtype="uint8", crs=src.crs, transform=src.transform, compress="deflate",
                       photometric="RGB", alpha="YES") as d:
        for i in range(3):
            d.write(np.clip(rgb[..., i], 0, 255).astype("uint8"), i + 1)
        d.write(alpha.astype("uint8"), 4)

    # profiles along the routes
    R = gpd.read_file(WORK / "routes.gpkg", layer="routes")
    rows = []
    for _, r in R.iterrows():
        line = r.geometry
        for dkm in np.arange(0, line.length, 50):
            p = line.interpolate(dkm)
            row, col = src.index(p.x, p.y)
            w = z[max(row - 2, 0):row + 3, max(col - 2, 0):col + 3]
            rows.append({"route": r.route, "profiel": r.profiel, "km": round(dkm / 1000, 2), "maaiveld_raw": float(np.percentile(w, 25))})
    P = pd.DataFrame(rows)
    P["maaiveld_m_nap"] = P.groupby(["route", "profiel"]).maaiveld_raw.transform(lambda s: s.rolling(11, center=True, min_periods=1).median()).round(2)
    P.drop(columns="maaiveld_raw").to_csv(OUT / "Eemwandeling_lengteprofielen.csv", index=False)
    print(P.groupby(["route", "profiel"]).maaiveld_m_nap.agg(["first", "last", "max"]).round(1))


if __name__ == "__main__":
    main()
