"""Step 06: build the QGIS / QField project output/Eemwandeling.qgz.

Run either
  - in QGIS: Plugins > Python Console > Show Editor > open this file > Run, or
  - from a shell with QGIS's Python:  python-qgis scripts/06_qgis_project.py
    (Windows: "C:\\Program Files\\QGIS 3.xx\\bin\\python-qgis.bat" scripts\\06_qgis_project.py)

The project uses relative paths, so the whole output/ folder can be copied to a phone for QField.
Background: PDOK BRT Achtergrondkaart (topographic, like TOP10NL; needs internet).
"""
import os
import sys
from pathlib import Path

from qgis.core import (QgsApplication, QgsProject, QgsVectorLayer, QgsRasterLayer, QgsCoordinateReferenceSystem,
                       QgsSymbol, QgsRendererCategory, QgsCategorizedSymbolRenderer, QgsSingleSymbolRenderer,
                       QgsPalLayerSettings, QgsTextFormat, QgsTextBufferSettings, QgsVectorLayerSimpleLabeling,
                       QgsEditorWidgetSetup, QgsDefaultValue, QgsFieldConstraints, QgsReferencedRectangle,
                       QgsRectangle, QgsLayerTreeGroup)
from qgis.PyQt.QtGui import QColor, QFont
from qgis.PyQt.QtCore import Qt

try:
    OUT = Path(__file__).resolve().parents[1] / "output"
except NameError:  # QGIS console without __file__: ask for the folder in the console instead
    OUT = Path(os.environ.get("EEM_OUTPUT", "output")).resolve()

standalone = QgsApplication.instance() is None
if standalone:
    app = QgsApplication([], False)
    app.initQgis()

GP = str(OUT / "Eemwandeling_kaartlagen.gpkg")
P = QgsProject.instance()
P.clear()
P.setCrs(QgsCoordinateReferenceSystem("EPSG:28992"))
P.setTitle("Eemwandeling – kaart voor onderweg")
root = P.layerTreeRoot()


def vl(layer, name):
    l = QgsVectorLayer(f"{GP}|layername={layer}", name, "ogr")
    assert l.isValid(), layer
    return l


def label(layer, expr, size=9, color="#1b2329", italic=False, bold=False, placement=None, is_expr=True):
    s = QgsPalLayerSettings()
    s.fieldName, s.isExpression = expr, is_expr
    f = QgsTextFormat()
    font = QFont("Arial"); font.setItalic(italic); font.setBold(bold)
    f.setFont(font); f.setSize(size); f.setColor(QColor(color))
    b = QgsTextBufferSettings(); b.setEnabled(True); b.setSize(1); b.setColor(QColor("white"))
    f.setBuffer(b)
    s.setFormat(f)
    if placement is not None:
        s.placement = placement
    layer.setLabeling(QgsVectorLayerSimpleLabeling(s))
    layer.setLabelsEnabled(True)


def sym(layer, **props):
    s = QgsSymbol.defaultSymbol(layer.geometryType())
    sl = s.symbolLayer(0)
    for k, v in props.items():
        getattr(sl, k)(v)
    return s


def categorized(layer, field, cats):
    items = []
    for value, label_, props in cats:
        items.append(QgsRendererCategory(value, sym(layer, **props), label_))
    layer.setRenderer(QgsCategorizedSymbolRenderer(field, items))


def group(name):
    return root.addGroup(name)


# ---------------- layers (added top to bottom) ----------------
g_notes, g_walk, g_water, g_base = group("Onderweg"), group("Wandeling"), group("Water"), group("Achtergrond")

# notes (editable in QField)
notes = vl("aantekeningen", "Aantekeningen (bewerkbaar)")
notes.setRenderer(QgsSingleSymbolRenderer(sym(notes, setColor=QColor("#e63946"), setSize=4.5, setStrokeColor=QColor("white"))))
from qgis.core import QgsSimpleMarkerSymbolLayerBase
notes.renderer().symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Star)
label(notes, "titel", 9, "#9d0208", bold=True, is_expr=False)
fi = notes.fields()
notes.setEditorWidgetSetup(fi.indexOf("categorie"), QgsEditorWidgetSetup("ValueMap", {"map": [
    {"opmerking": "opmerking"}, {"waterdiertjes": "waterdiertjes"}, {"verhaal": "verhaal"},
    {"meting": "meting"}, {"route": "route (pad, afsluiting, oversteek)"}, {"foto": "foto"}]}))
notes.setEditorWidgetSetup(fi.indexOf("foto"), QgsEditorWidgetSetup("ExternalResource", {
    "DocumentViewer": 1, "FileWidget": True, "FileWidgetButton": True, "RelativeStorage": 1, "StorageMode": 0}))
notes.setEditorWidgetSetup(fi.indexOf("notitie"), QgsEditorWidgetSetup("TextEdit", {"IsMultiline": True}))
notes.setEditorWidgetSetup(fi.indexOf("datum"), QgsEditorWidgetSetup("DateTime", {"allow_null": True, "calendar_popup": True,
                                                                                 "display_format": "yyyy-MM-dd HH:mm", "field_format": "yyyy-MM-dd HH:mm:ss"}))
notes.setDefaultValueDefinition(fi.indexOf("datum"), QgsDefaultValue("now()"))
notes.setDefaultValueDefinition(fi.indexOf("auteur"), QgsDefaultValue("@cloud_username"))
P.addMapLayer(notes, False); g_notes.addLayer(notes)

# stops
stops = vl("stopplaatsen", "Stopplaatsen")
CAT = [("beekherstel", "Beekherstel", "#2a9d8f"), ("geschiedenis", "Geschiedenis van het water", "#8d5524"),
       ("waterdiertjes", "Waterdiertjes zoeken", "#1d70b8"), ("verhalen", "Verhalen van mensen", "#e9a03b"),
       ("ontmoeten", "Samenkomen bij het water", "#f4d35e"), ("beek", "De beek zelf", "#6c9bd2"),
       ("waterkwaliteit", "Waterkwaliteit (rwzi)", "#444444"),
       ("water_en_wijk", "Water en de stad (optioneel)", "#c77dff")]
categorized(stops, "categorie", [(c, l, {"setColor": QColor(col), "setSize": 5, "setStrokeColor": QColor("#1b2329")}) for c, l, col in CAT])
label(stops, "\"id\" || ' ' || \"naam\"", 9, bold=True)
P.addMapLayer(stops, False); g_walk.addLayer(stops)

rw = vl("rwzi", "Rwzi's")
categorized(rw, "eem_systeem", [(1, "rwzi in Eem-systeem", {"setColor": QColor("#222"), "setSize": 3.2}),
                                (0, "andere zuivering", {"setColor": QColor("#999"), "setSize": 2.6})])
for r in rw.renderer().categories():
    r.symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Square)
P.addMapLayer(rw, False); g_walk.addLayer(rw)

km = vl("km_punten", "Kilometerpunten")
km.setRenderer(QgsSingleSymbolRenderer(sym(km, setColor=QColor("white"), setSize=2, setStrokeColor=QColor("#d62839"))))
label(km, "\"route\" || ' ' || \"km\" || ' km'", 7, "#d62839")
km.setSubsetString("\"profiel\" = 'water'")
P.addMapLayer(km, False); g_walk.addLayer(km)

routes = vl("routes", "Routes")
items = []
for r, nm, col in (("L", "Lunterse Beek", "#d62839"), ("V", "Valkse Beek", "#7b2cbf"), ("H", "Grift en Heiligenbergerbeek", "#0a9396")):
    for prof, pn, dash in (("water", "dicht bij water", False), ("onverhard", "zo veel mogelijk onverhard", True)):
        sy = sym(routes, setColor=QColor(col), setWidth=1.4 if not dash else 1.1)
        if dash:
            sy.symbolLayer(0).setPenStyle(Qt.DashLine)
        items.append(QgsRendererCategory(f"{r}_{prof}", sy, f"{nm} ({pn})"))
routes.setRenderer(QgsCategorizedSymbolRenderer("\"route\" || '_' || \"profiel\"", items))
P.addMapLayer(routes, False); g_walk.addLayer(routes)

bg = QgsVectorLayer(f"{GP}|layername=route_bgt", "Route volgens BGT (controle)", "ogr")
if bg.isValid():
    categorized(bg, "soort", [(k, k, {"setColor": QColor(c), "setWidth": 1.0}) for k, c in (
        ("voetpad", "#1b7a3a"), ("onverhard pad", "#7a4a1b"), ("fietspad", "#c0392b"), ("onverharde weg", "#b08850"),
        ("weg", "#6b6b6b"), ("geen BGT-weg", "#d4a017"))])
    P.addMapLayer(bg, False); g_walk.addLayer(bg)
    root.findLayer(bg.id()).setItemVisibilityChecked(False)

wr = vl("wandelroutes", "Klompenpaden en streekpaden (OSM)")
categorized(wr, "soort", [(k, k, {"setColor": QColor(c), "setWidth": w}) for k, c, w in (
    ("Klompenpad", "#5f8a1e", 0.7), ("streekpad", "#a0522d", 0.5), ("LAW-route", "#a0522d", 0.5), ("lokale wandelroute", "#8a7a3a", 0.4))])
for c in wr.renderer().categories():
    c.symbol().symbolLayer(0).setPenStyle(Qt.DotLine if c.value() == "Klompenpad" else Qt.DashLine)
label(wr, "naam", size=7, color="#3d5a12", italic=True, placement=QgsPalLayerSettings.Curved, is_expr=False)
P.addMapLayer(wr, False); g_walk.addLayer(wr)

paden = vl("wegen_en_paden", "Wegen en paden (OpenStreetMap, offline)")
categorized(paden, "soort_pad", [
    ("onverhard pad", "onverhard pad", {"setColor": QColor("#8a5a2b"), "setWidth": 0.5}),
    ("voetpad", "voetpad", {"setColor": QColor("#2b9348"), "setWidth": 0.45}),
    ("fietspad", "fietspad", {"setColor": QColor("#c1121f"), "setWidth": 0.35}),
    ("weg", "weg", {"setColor": QColor("#9a9a9a"), "setWidth": 0.3})])
for c in paden.renderer().categories():
    if c.value() == "onverhard pad":
        c.symbol().symbolLayer(0).setPenStyle(Qt.DashLine)
P.addMapLayer(paden, False); g_walk.addLayer(paden)
root.findLayer(paden.id()).setItemVisibilityChecked(False)  # BRT shows roads when online; switch on offline

chk = vl("controlepunten", "Controlepunten (veldverkenning)")
categorized(chk, "soort", [("kruising", "kruising met hoofdweg/spoor", {"setColor": QColor("#ff006e"), "setSize": 3}),
                           ("langs weg", "stuk langs weg met gemengd verkeer", {"setColor": QColor("#fb8500"), "setSize": 3}),
                           ("stop", "aandachtspunt bij stop", {"setColor": QColor("#ffbe0b"), "setSize": 3})])
for c in chk.renderer().categories():
    c.symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Triangle)
label(chk, "\"route\" || ' km ' || \"km\"", 7, "#9d0208")
chk.setSubsetString("\"profiel\" = 'water'")
P.addMapLayer(chk, False); g_walk.insertLayer(0, chk)

wm = vl("water_en_mensen", "Water en mensen (verenigingen, verhuur)")
wm.setRenderer(QgsSingleSymbolRenderer(sym(wm, setColor=QColor("#00b4d8"), setSize=4, setStrokeColor=QColor("#03045e"))))
wm.renderer().symbol().symbolLayer(0).setShape(QgsSimpleMarkerSymbolLayerBase.Diamond)
label(wm, "naam", 8, "#03045e", is_expr=False)
P.addMapLayer(wm, False); g_walk.insertLayer(1, wm)

g_ref = root.insertGroup(3, "Referentie (TOP10NL)")
nm = vl("namen", "Namen (plaatsen, polders)")
nm.setSubsetString("\"type\" IN ('woonkern','deelkern','buurtschap','gehucht','polder','heuvel, berg','heidegebied','bosgebied')")
nm.setRenderer(QgsSingleSymbolRenderer(sym(nm, setColor=QColor(0, 0, 0, 0), setSize=0.1, setStrokeColor=QColor(0, 0, 0, 0))))
label(nm, "naam", 9, "#333333", bold=True, is_expr=False)
P.addMapLayer(nm, False); g_ref.addLayer(nm)
hwl = vl("hoofdwegen", "Hoofdwegen")
categorized(hwl, "typeweg", [("autosnelweg", "autosnelweg", {"setColor": QColor("#e76f51"), "setWidth": 0.9}),
                             ("hoofdweg", "hoofdweg", {"setColor": QColor("#f4a261"), "setWidth": 0.7}),
                             ("regionale weg", "regionale weg", {"setColor": QColor("#e9c46a"), "setWidth": 0.5})])
P.addMapLayer(hwl, False); g_ref.addLayer(hwl)
spl = vl("spoor", "Spoor")
spl.setRenderer(QgsSingleSymbolRenderer(sym(spl, setColor=QColor("#333333"), setWidth=0.5)))
spl.renderer().symbol().symbolLayer(0).setPenStyle(Qt.DashLine)
P.addMapLayer(spl, False); g_ref.addLayer(spl)

for layer, name, kind in [("eem_systeem_vlak", "Eem-systeem (vlak)", "fill"), ("eem_systeem_lijn", "Eem-systeem (beken)", "line"),
                          ("waterlopen_vlak", "Overig water (vlak)", "fill"), ("waterlopen_lijn", "Overig water (lijn)", "line")]:
    l = vl(layer, name)
    main = layer.startswith("eem")
    if kind == "fill":
        l.setRenderer(QgsSingleSymbolRenderer(sym(l, setColor=QColor("#1f6fb4" if main else "#9cc3e4"), setStrokeColor=QColor("#1f6fb4" if main else "#7fb0da"))))
    else:
        l.setRenderer(QgsSingleSymbolRenderer(sym(l, setColor=QColor("#1f6fb4" if main else "#7fb0da"), setWidth=0.9 if main else 0.25)))
    if layer == "eem_systeem_lijn":
        label(l, "naam", 9, "#0d3d6b", italic=True, is_expr=False, placement=QgsPalLayerSettings.Line)
    P.addMapLayer(l, False); g_water.addLayer(l)

relief = QgsRasterLayer(str(OUT / "Eemwandeling_hoogte_beekdal_RD.tif"), "Hoogte beekdal (AHN, m NAP)")
relief.renderer().setOpacity(0.8)
P.addMapLayer(relief, False); g_base.addLayer(relief)

dem = QgsRasterLayer(str(OUT / "Eemwandeling_AHN_hoogte_25m_RD.tif"), "AHN hoogte (waarden, m NAP)")
P.addMapLayer(dem, False); g_base.addLayer(dem)
root.findLayer(dem.id()).setItemVisibilityChecked(False)

wmts = ("contextualWMSLegend=0&crs=EPSG:28992&dpiMode=7&featureCount=10&format=image/png&layers=standaard"
        "&styles=default&tileMatrixSet=EPSG:28992&url=https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0?"
        "request%3DGetCapabilities%26service%3DWMTS")
brt = QgsRasterLayer(wmts, "BRT Achtergrondkaart (PDOK, online)", "wms")
P.addMapLayer(brt, False); g_base.addLayer(brt)
if not brt.isValid():
    print("Let op: BRT-achtergrondkaart niet geladen (geen internet?). De laag staat wel in het project.")

# ---------------- project settings ----------------
P.writeEntry("Paths", "/Absolute", False)                     # relative paths -> portable to QField
R = routes.extent(); R.grow(2500)
P.viewSettings().setDefaultViewExtent(QgsReferencedRectangle(R, P.crs()))
P.viewSettings().setPresetFullExtent(QgsReferencedRectangle(R, P.crs()))
out = OUT / "Eemwandeling.qgz"
ok = P.write(str(out))
print("Project opgeslagen:" if ok else "Opslaan mislukt:", out)

if standalone:
    app.exitQgis()
