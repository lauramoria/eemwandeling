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
from qgis.core import (QgsApplication, QgsCategorizedSymbolRenderer, QgsCoordinateReferenceSystem,
                       QgsDefaultValue, QgsEditorWidgetSetup, QgsPalLayerSettings, QgsProject, QgsRasterLayer,
                       QgsReferencedRectangle, QgsRendererCategory, QgsSimpleMarkerSymbolLayerBase,
                       QgsSingleSymbolRenderer, QgsSymbol, QgsTextBufferSettings, QgsTextFormat, QgsVectorLayer,
                       QgsVectorLayerSimpleLabeling)
from qgis.PyQt.QtCore import Qt
from qgis.PyQt.QtGui import QColor, QFont

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "release").resolve()
PKG = OUT / "qfield"
if PKG.exists():
    shutil.rmtree(PKG)
PKG.mkdir(parents=True)

shutil.copy(OUT / "Eemwandeling_veld.gpkg", PKG / "Eemwandeling_veld.gpkg")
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


def vl(layer, name):
    lyr = QgsVectorLayer(f"{GP}|layername={layer}", name, "ogr")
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

# Notes: editable in QField
notes = vl("aantekeningen", "Aantekeningen (bewerkbaar)")
notes.setRenderer(QgsSingleSymbolRenderer(sym(notes, setColor=QColor("#e63946"), setSize=4.5,
                                              setStrokeColor=QColor("white"))))
notes.renderer().symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Star)
label(notes, "titel", 9, "#9d0208", bold=True, is_expr=False)
fi = notes.fields()
notes.setEditorWidgetSetup(fi.indexOf("categorie"), QgsEditorWidgetSetup("ValueMap", {"map": [
    {"opmerking": "opmerking"}, {"waterdiertjes": "waterdiertjes"}, {"verhaal": "verhaal"},
    {"meting": "meting"}, {"route (pad, afsluiting, oversteek)": "route"}, {"foto": "foto"}]}))
notes.setEditorWidgetSetup(fi.indexOf("foto"), QgsEditorWidgetSetup("ExternalResource", {
    "DocumentViewer": 1, "FileWidget": True, "FileWidgetButton": True, "RelativeStorage": 1, "StorageMode": 0}))
notes.setEditorWidgetSetup(fi.indexOf("notitie"), QgsEditorWidgetSetup("TextEdit", {"IsMultiline": True}))
notes.setDefaultValueDefinition(fi.indexOf("datum"), QgsDefaultValue("now()"))
notes.setDefaultValueDefinition(fi.indexOf("auteur"), QgsDefaultValue("@cloud_username"))
P.addMapLayer(notes, False); g_notes.addLayer(notes)

# Checklist "Te controleren": tick off in the field
chk = vl("te_controleren", "Te controleren (afvinken)")
categorized(chk, "gecontroleerd", [
    (False, "nog controleren", {"setColor": QColor("#ff006e"), "setSize": 3.4}),
    (True, "gecontroleerd", {"setColor": QColor("#2a9d8f"), "setSize": 2.6})])
for c in chk.renderer().categories():
    c.symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Triangle)
label(chk, "\"route\" || ' km ' || \"km\"", 7, "#9d0208")
fc = chk.fields()
chk.setEditorWidgetSetup(fc.indexOf("gecontroleerd"), QgsEditorWidgetSetup("CheckBox", {
    "CheckedState": "1", "UncheckedState": "0"}))
chk.setEditorWidgetSetup(fc.indexOf("opmerking"), QgsEditorWidgetSetup("TextEdit", {"IsMultiline": True}))
cfg = chk.editFormConfig()
for f in ("profiel", "route", "km", "soort", "omschrijving"):  # keep the original fields read-only in the form
    cfg.setReadOnly(fc.indexOf(f), True)
chk.setEditFormConfig(cfg)
P.addMapLayer(chk, False); g_notes.addLayer(chk)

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
    "Laag 'Te controleren (afvinken)': tik een punt aan, vink 'gecontroleerd' aan en schrijf een opmerking.\n"
    "Laag 'Aantekeningen (bewerkbaar)': punt toevoegen met titel, notitie, categorie en foto.\n"
    "De achtergrondkaart (BRT, PDOK) heeft internet nodig. De REM-laag staat standaard uit.\n"
    "GPX-bestanden: per route en profiel, voor elke wandelapp.\n", encoding="utf-8")

zpath = OUT / "Eemwandeling_QField.zip"
zpath.unlink(missing_ok=True)
with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(PKG.iterdir()):
        z.write(f, f.name)
print(f"QField package: {zpath} ({zpath.stat().st_size / 1e6:.1f} MB)")
