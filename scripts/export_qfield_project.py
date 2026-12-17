"""Build a ready-to-use QField package from the release GeoPackage.

Runs after scripts/export_veld_en_word.R (which writes <out>/Eemwandeling_veld.gpkg and the GPX files).
Adds a QGIS project with styling, the REM of the Eem as a raster (from web/rem.webp, georeferenced with
web/rem.json) and the PDOK BRT background map (online), and zips it all into <out>/Eemwandeling_QField.zip.
In QField: "Import URL" with the release link, then open Eemwandeling.qgs.

Needs PyQGIS (QGIS 3.x) and GDAL; headless:  QT_QPA_PLATFORM=offscreen python3 scripts/export_qfield_project.py release
"""
import json
import shutil
import sys
import zipfile
from pathlib import Path

from osgeo import gdal, osr
from qgis.core import (Qgis, QgsApplication, QgsCategorizedSymbolRenderer, QgsCoordinateReferenceSystem,
                       QgsDefaultValue, QgsEditorWidgetSetup, QgsPalLayerSettings, QgsProject, QgsRasterLayer,
                       QgsReferencedRectangle, QgsRendererCategory, QgsSimpleMarkerSymbolLayerBase,
                       QgsSingleSymbolRenderer, QgsSnappingConfig, QgsSymbol, QgsTolerance, QgsTextBufferSettings, QgsTextFormat, QgsVectorLayer,
                       QgsVectorLayerSimpleLabeling)
from qgis.PyQt.QtCore import Qt
from qgis.PyQt.QtGui import QColor, QFont

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "qgis"))
from veldcontroles_form import CHOICES, setup_check_points, setup_field_checks  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "release").resolve()
PKG = OUT / "qfield"
if PKG.exists():
    shutil.rmtree(PKG)
PKG.mkdir(parents=True)

shutil.copy(OUT / "Eemwandeling_veld.gpkg", PKG / "Eemwandeling_veld.gpkg")
shutil.copy(OUT / "Eemwandeling_veldcontroles.gpkg", PKG / "Eemwandeling_veldcontroles.gpkg")
for gpx in OUT.glob("*.gpx"):
    shutil.copy(gpx, PKG / gpx.name)


def rem_geotiff(dst):
    """Georeference the web REM image (Leaflet image overlay, so linear in Web Mercator) as a GeoTIFF."""
    meta = json.loads((ROOT / "web" / "rem.json").read_text())
    (s, w), (n, e) = meta["bounds"]
    merc = osr.SpatialReference(); merc.ImportFromEPSG(3857)
    wgs = osr.SpatialReference(); wgs.ImportFromEPSG(4326)
    wgs.SetAxisMappingStrategy(osr.OAMS_TRADITIONAL_GIS_ORDER)
    tr = osr.CoordinateTransformation(wgs, merc)
    x0, y0, _ = tr.TransformPoint(w, s)
    x1, y1, _ = tr.TransformPoint(e, n)
    gdal.Translate(str(dst), str(ROOT / "web" / "rem.webp"), format="GTiff", outputSRS="EPSG:3857",
                   outputBounds=[x0, y1, x1, y0], creationOptions=["COMPRESS=DEFLATE"])


rem_tif = PKG / "Eemwandeling_REM.tif"
rem_ok = (ROOT / "web" / "rem.webp").exists() and (ROOT / "web" / "rem.json").exists()
if rem_ok:
    rem_tif.unlink(missing_ok=True)
    rem_geotiff(rem_tif)

app = QgsApplication([], False)
app.initQgis()

GP = str(PKG / "Eemwandeling_veld.gpkg")
P = QgsProject.instance()
P.clear()
P.setCrs(QgsCoordinateReferenceSystem("EPSG:28992"))
P.setTitle("Eemwandeling – kaart voor onderweg")
root = P.layerTreeRoot()


def vl(layer, name, gpkg=None):
    lyr = QgsVectorLayer(f"{gpkg or GP}|layername={layer}", name, "ogr")
    if not lyr.isValid():
        raise RuntimeError(f"layer {layer} not valid")
    return lyr


def sym(layer, **props):
    s = QgsSymbol.defaultSymbol(layer.geometryType())
    sl = s.symbolLayer(0)
    for k, v in props.items():
        getattr(sl, k)(v)
    return s


def categorized(layer, field, cats):
    layer.setRenderer(QgsCategorizedSymbolRenderer(
        field, [QgsRendererCategory(v, sym(layer, **p), lab) for v, lab, p in cats]))


def label(layer, expr, size=9, color="#1b2329", bold=False, is_expr=True):
    s = QgsPalLayerSettings()
    s.fieldName, s.isExpression = expr, is_expr
    f = QgsTextFormat()
    font = QFont("Arial"); font.setBold(bold)
    f.setFont(font); f.setSize(size); f.setColor(QColor(color))
    b = QgsTextBufferSettings(); b.setEnabled(True); b.setSize(1); b.setColor(QColor("white"))
    f.setBuffer(b)
    s.setFormat(f)
    layer.setLabeling(QgsVectorLayerSimpleLabeling(s))
    layer.setLabelsEnabled(True)


g_notes, g_walk, g_base = root.addGroup("Onderweg"), root.addGroup("Wandeling"), root.addGroup("Achtergrond")

# Own points, for places without a check point; in their own file
field = vl("veldcontroles", "Eigen punt toevoegen", str(PKG / "Eemwandeling_veldcontroles.gpkg"))
P.addMapLayer(field, False)

# Earlier field checks (data/veldcontroles_status.csv: verdict, date, place), read-only
old = None
if gdal.OpenEx(GP).GetLayerByName("eerdere_controles") is not None:
    old = vl("eerdere_controles", "Eerdere veldcontroles")
    categorized(old, "oordeel", [(c, c, {"setColor": QColor(col), "setSize": 3}) for c, col, _ in CHOICES])
    old.setReadOnly(True)
    P.addMapLayer(old, False); g_notes.addLayer(old)

# Checklist "Te controleren": tap a triangle and fill in the form. It turns green once it has a verdict, or when
# an own point or an earlier field check lies within 30 m
chk = vl("te_controleren", "Te controleren")
near = " or ".join(f"array_length(overlay_nearest('{lyr.id()}', $id, max_distance:=30)) > 0"
                   for lyr in (field, old) if lyr is not None)
chk.setRenderer(QgsCategorizedSymbolRenderer(f"if(coalesce(\"oordeel\", '') <> '' or coalesce({near}, false), 'gedaan', 'open')", [
    QgsRendererCategory("open", sym(chk, setColor=QColor("#ff006e"), setSize=3.4), "nog controleren"),
    QgsRendererCategory("gedaan", sym(chk, setColor=QColor("#2a9d8f"), setSize=2.6), "veldcontrole gedaan")]))
for c in chk.renderer().categories():
    c.symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Triangle)
label(chk, "\"route\" || ' km ' || \"km\"", 7, "#9d0208")
setup_check_points(chk)
chk.setDisplayExpression("\"route\" || ' (' || \"profiel\" || ') km ' || format_number(\"km\", 1) || ': ' || \"soort\"")
P.addMapLayer(chk, False)
g_notes.insertLayer(0, chk)
g_notes.insertLayer(1, field)

# Stops
stops = vl("stopplaatsen", "Stopplaatsen")
CAT = [("beekherstel", "Beekherstel", "#2a9d8f"), ("geschiedenis", "Geschiedenis van het water", "#8d5524"),
       ("waterdiertjes", "Waterdiertjes zoeken", "#1d70b8"), ("verhalen", "Verhalen van mensen", "#e9a03b"),
       ("ontmoeten", "Samenkomen bij het water", "#f4d35e"), ("beek", "De beek zelf", "#6c9bd2"),
       ("waterkwaliteit", "Waterkwaliteit (rwzi)", "#444444"), ("water_en_wijk", "Water en de stad (optioneel)", "#c77dff")]
categorized(stops, "categorie", [(c, lab, {"setColor": QColor(col), "setSize": 5, "setStrokeColor": QColor("#1b2329")})
                                 for c, lab, col in CAT])
label(stops, "\"id\" || ' ' || \"naam\"", 9, bold=True)
P.addMapLayer(stops, False); g_walk.addLayer(stops)

wm = vl("water_en_mensen", "Water en mensen")
wm.setRenderer(QgsSingleSymbolRenderer(sym(wm, setColor=QColor("#00b4d8"), setSize=4, setStrokeColor=QColor("#03045e"))))
wm.renderer().symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Diamond)
P.addMapLayer(wm, False); g_walk.addLayer(wm)
root.findLayer(wm.id()).setItemVisibilityChecked(False)

rw = vl("rwzi", "Rwzi's")
categorized(rw, "eem_systeem", [(1, "rwzi in Eem-systeem", {"setColor": QColor("#222"), "setSize": 3.2}),
                                (0, "andere zuivering", {"setColor": QColor("#999"), "setSize": 2.6})])
for c in rw.renderer().categories():
    c.symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Square)
P.addMapLayer(rw, False); g_walk.addLayer(rw)

routes = vl("routes", "Routes")
items = []
for r, nm, col in (("L", "Lunterse Beek", "#d62839"), ("V", "Valkse Beek", "#7b2cbf"),
                   ("H", "Grift en Heiligenbergerbeek", "#0a9396")):
    for prof, pn, dash in (("water", "dicht bij water", False), ("onverhard", "zo veel mogelijk onverhard", True)):
        sy = sym(routes, setColor=QColor(col), setWidth=1.1 if dash else 1.4)
        if dash:
            sy.symbolLayer(0).setPenStyle(Qt.DashLine)
        items.append(QgsRendererCategory(f"{r}_{prof}", sy, f"{nm} ({pn})"))
routes.setRenderer(QgsCategorizedSymbolRenderer("\"route\" || '_' || \"profiel\"", items))
P.addMapLayer(routes, False); g_walk.addLayer(routes)
setup_field_checks(field, chk.id(), routes.id())
sc = P.snappingConfig()  # new checks snap onto check points and routes (QField: magnet button)
sc.setEnabled(True)
sc.setMode(QgsSnappingConfig.AdvancedConfiguration)
for lyr in (chk, routes):
    sc.setIndividualLayerSettings(lyr, QgsSnappingConfig.IndividualLayerSettings(
        True, Qgis.SnappingTypes(Qgis.SnappingType.Vertex | Qgis.SnappingType.Segment), 12, QgsTolerance.Pixels, 0.0, 0.0))
P.setSnappingConfig(sc)

if rem_ok:
    rem = QgsRasterLayer(str(rem_tif), "REM: hoogte t.o.v. het water (m)")
    rem.renderer().setOpacity(0.75)
    P.addMapLayer(rem, False); g_base.addLayer(rem)
    root.findLayer(rem.id()).setItemVisibilityChecked(False)

wmts = ("contextualWMSLegend=0&crs=EPSG:28992&dpiMode=7&featureCount=10&format=image/png&layers=standaard"
        "&styles=default&tileMatrixSet=EPSG:28992&url=https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0?"
        "request%3DGetCapabilities%26service%3DWMTS")
brt = QgsRasterLayer(wmts, "BRT Achtergrondkaart (PDOK, online)", "wms")
if not brt.isValid():  # no internet at build time: fall back to the XYZ tiles of the same map
    brt = QgsRasterLayer("type=xyz&url=https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0/standaard/"
                         "EPSG:3857/%7Bz%7D/%7Bx%7D/%7By%7D.png&zmax=19&zmin=0",
                         "BRT Achtergrondkaart (PDOK, online)", "wms")
P.addMapLayer(brt, False); g_base.addLayer(brt)

P.writeEntry("Paths", "/Absolute", False)  # relative paths, so the folder works on a phone
ext = routes.extent(); ext.grow(2500)
P.viewSettings().setDefaultViewExtent(QgsReferencedRectangle(ext, P.crs()))
qgs = PKG / "Eemwandeling.qgs"
if not P.write(str(qgs)):
    raise RuntimeError("could not write project")
app.exitQgis()

(PKG / "LEESMIJ_QField.txt").write_text(
    "Eemwandeling: kaart voor onderweg (werkversie; routes zijn berekend, niet verkend)\n\n"
    "QField: Import URL met de releaselink, of pak deze zip uit op de telefoon. Open Eemwandeling.qgs.\n"
    "Controleren: tik op een roze driehoek ('Te controleren'), tik op het potlood, kies een oordeel, vul eventueel\n"
    "een opmerking en foto in en sla op. De driehoek wordt groen.\n"
    "Een plek zonder driehoek: laag 'Eigen punt toevoegen', potlood, schuif de kaart onder het kruisje en tik op +.\n"
    "Terug naar de laptop: deel de hele projectmap (zip) vanuit QField naar\n"
    "Google Drive, map DrinkbareEem/veld/terug. Draai op de laptop Rscript scripts/import_veldcontroles.R,\n"
    "daarna de pipeline, en commit data/veldcontroles_status.csv en web/ (opmerkingen en foto's blijven lokaal).\n"
    "De achtergrondkaart (BRT, PDOK) heeft internet nodig. De REM-laag staat standaard uit.\n"
    "GPX-bestanden: per route en profiel, voor elke wandelapp.\n", encoding="utf-8")

zpath = OUT / "Eemwandeling_QField.zip"
zpath.unlink(missing_ok=True)
with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(PKG.iterdir()):
        z.write(f, f.name)
print(f"QField package: {zpath} ({zpath.stat().st_size / 1e6:.1f} MB)")
