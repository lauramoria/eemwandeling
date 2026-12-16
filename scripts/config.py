"""Shared settings for the Eemwandeling map pipeline."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"          # hand-made input tables (stops, rwzi names)
RAW = ROOT / "data" / "raw"   # downloads from PDOK (step 01)
WORK = ROOT / "work"          # intermediate files
OUT = ROOT / "output"         # deliverables (GeoPackage, GeoTIFF, GPX, CSV)
for p in (RAW, WORK, OUT):
    p.mkdir(parents=True, exist_ok=True)

CRS = 28992                                   # RD New
BBOX_WGS84 = (5.28, 51.94, 5.78, 52.33)       # lon/lat: Gelderse Vallei to Eemmeer
AHN_BBOX_RD = (128000, 430000, 198000, 497000)   # ruim om de routes: ook op een breed of hoog scherm overal hoogte
AHN_RES = 25                                  # metres; PDOK resamples dtm_05m on request

PDOK_TOP10NL = "https://api.pdok.nl/brt/top10nl/ogc/v1/collections/"
PDOK_AHN_WCS = "https://service.pdok.nl/rws/ahn/wcs/v1_0"

# Waterways of the Eem system (TOP10NL name -> display name).
# Selection follows the working document "Nutrienten en natuur in het stroomgebied van de Eem".
EEM_SYSTEEM = {
    "Eem": "Eem",
    "Valleikanaal": "Valleikanaal",
    "Valleikanaal|Bisschop Davidsgrift": "Valleikanaal",
    "Woudenbergsche Grift": "Woudenbergse Grift",
    "Heiligenbergerbeek": "Heiligenbergerbeek",
    "Lunterse Beek": "Lunterse Beek",
    "Barneveldsche Beek": "Barneveldse Beek",
    "Kleine Barneveldsche Beek": "Kleine Barneveldse Beek",
    "Esvelderbeek": "Esvelderbeek",
    "Hoevelakensche Beek": "Hoevelakense Beek",
    "Groote Valksche Beek": "Grote Valkse Beek",
    "Kleine Valksche Beek": "Kleine Valkse Beek",
    "Valksche Beek": "Valkse Beek",
    "Moorsterbeek": "Moorsterbeek",
    "Modderbeek": "Modderbeek",
    "Zijdewetering": "Zijdewetering",
    "Nederwoudsche Beek": "Nederwoudse Beek",
    "Heigraaf": "Heigraaf",
    "Eemmeer": "Eemmeer",
    "Eemnesservaart": "Eemnesservaart",
}

# Routes: stops with route code L (Lunteren) or V (Valkse Beek), followed by the common Eem part (E).
ROUTES = {
    "L": "Route Lunterse Beek (start Lunteren)",
    "V": "Route Valkse Beek (start Wekerom)",
    "H": "Route Woudenbergse Grift en Heiligenbergerbeek (start Veenendaal)",
}

# Walking cost factors for TOP10NL road types (lower = preferred).
COST_TYPEWEG = {"regionale weg": 4.0, "lokale weg": 1.6, "straat": 1.3}
COST_GEBRUIK = {"voetgangers": 0.85, "fietsers, bromfietsers": 1.0, "gemengd verkeer": 1.1, "busverkeer": 3.0}
COST_ONVERHARD = 0.85          # multiplier for unpaved / half-paved
WATER_PULL = 0.9               # how strongly the route is drawn to the water
WATER_PULL_SCALE_M = 60.0      # distance scale of that pull
CORRIDOR_M = 500               # width either side of the Eem system where the elevation is shown strongest
OUTSIDE_OPACITY = 0.95         # elevation opacity outside that corridor (Heuvelrug, Veluwe); 0 = valley only
PADEN_BUFFER_M = 1500          # local roads/paths within this distance of a route; None = whole map area

# Two route profiles. "water": as close to the water as possible. "onverhard": avoid paved roads and cycle paths.
# Factors per TOP10NL road class (lower = preferred); pull = how strongly the route is drawn to the water.
PROFIELEN = {
    "water": {"naam": "dicht bij het water", "onverhard": 0.85, "voetpad": 0.85, "fietspad": 1.0, "straat": 1.3,
              "overig": 1.1, "lokale weg": 1.6, "regionale weg": 4.0, "busverkeer": 3.0, "pull": 0.9, "wandelroute": 0.85},
    "onverhard": {"naam": "zo veel mogelijk onverhard", "onverhard": 0.45, "voetpad": 0.8, "fietspad": 2.2, "straat": 2.2,
                  "overig": 1.7, "lokale weg": 3.0, "regionale weg": 7.0, "busverkeer": 5.0, "pull": 0.3, "wandelroute": 0.75},
}

# network for routing: "wegen_osm" (OpenStreetMap, detailed paths, step 02b) or "wegen" (TOP10NL)
NETWERK = "wegen_osm"
