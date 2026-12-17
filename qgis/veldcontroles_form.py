"""Forms and style of the field-check layers (PyQGIS): own points and the check points.

Used by scripts/export_qfield_project.py (QField package) and, once, to put the same
layer into the template qgis/Eemwandeling.qgs. The verdicts must match
field_check_choices() in R/fieldchecks.R.
"""
from qgis.core import (QgsAttributeEditorField, QgsCategorizedSymbolRenderer, QgsDefaultValue, QgsEditFormConfig,
                       QgsEditorWidgetSetup, QgsRendererCategory, QgsSimpleMarkerSymbolLayerBase, QgsSymbol)
from qgis.PyQt.QtGui import QColor

CHOICES = [  # verdict, colour, marker
    ("prima om te lopen", "#2a9d8f", QgsSimpleMarkerSymbolLayerBase.Circle),
    ("alternatieve route zoeken", "#f4a261", QgsSimpleMarkerSymbolLayerBase.Diamond),
    ("niet begaanbaar", "#d62828", QgsSimpleMarkerSymbolLayerBase.Cross2),
    ("geen toegang (privé)", "#7b2cbf", QgsSimpleMarkerSymbolLayerBase.Square),
    ("nog niet bekeken", "#8d99ae", QgsSimpleMarkerSymbolLayerBase.Circle),
    ("opmerking", "#1d70b8", QgsSimpleMarkerSymbolLayerBase.Star),
]


def setup_check_points(layer):
    """Make the check points themselves the form: verdict, remark and photo are filled in on the point."""
    f = layer.fields()
    w = layer.setEditorWidgetSetup
    w(f.indexOf("oordeel"), QgsEditorWidgetSetup("ValueMap", {"map": [{c: c} for c, _, _ in CHOICES]}))
    for name in ("opmerking", "omschrijving", "uitleg", "ook_op"):
        w(f.indexOf(name), QgsEditorWidgetSetup("TextEdit", {"IsMultiline": True}))
    w(f.indexOf("foto"), QgsEditorWidgetSetup("ExternalResource", {
        "DocumentViewer": 1, "FileWidget": True, "FileWidgetButton": True, "RelativeStorage": 1, "StorageMode": 0}))
    w(f.indexOf("datum"), QgsEditorWidgetSetup("DateTime", {
        "display_format": "dd-MM-yyyy HH:mm", "field_format": "yyyy-MM-dd HH:mm:ss", "calendar_popup": True}))
    # date of the last change, filled in automatically
    layer.setDefaultValueDefinition(f.indexOf("datum"), QgsDefaultValue("now()", True))
    layer.setFieldAlias(f.indexOf("ook_op"), "Zelfde plek op")

    form = layer.editFormConfig()
    form.setLayout(QgsEditFormConfig.TabLayout)
    root = form.invisibleRootContainer()
    root.clear()
    for name in ("omschrijving", "oordeel", "opmerking", "foto", "uitleg", "ook_op", "route", "profiel", "km", "datum"):
        root.addChildElement(QgsAttributeEditorField(name, f.indexOf(name), root))
    for i in range(f.count()):
        form.setReadOnly(i, f.at(i).name() not in ("oordeel", "opmerking", "foto"))
    layer.setEditFormConfig(form)


def setup_field_checks(layer, checks_layer_id, routes_layer_id, radius=30):
    """Value list, defaults (route, km and check point of the nearest check point or route), photo, style."""
    f = layer.fields()
    w = layer.setEditorWidgetSetup
    w(f.indexOf("oordeel"), QgsEditorWidgetSetup("ValueMap", {"map": [{c: c} for c, _, _ in CHOICES]}))
    w(f.indexOf("opmerking"), QgsEditorWidgetSetup("TextEdit", {"IsMultiline": True}))
    w(f.indexOf("foto"), QgsEditorWidgetSetup("ExternalResource", {
        "DocumentViewer": 1, "FileWidget": True, "FileWidgetButton": True, "RelativeStorage": 1, "StorageMode": 0}))
    w(f.indexOf("uuid"), QgsEditorWidgetSetup("Hidden", {}))
    w(f.indexOf("datum"), QgsEditorWidgetSetup("DateTime", {
        "display_format": "dd-MM-yyyy HH:mm", "field_format": "yyyy-MM-dd HH:mm:ss", "calendar_popup": True}))

    def nearest(field_expr, layer_id, dist):
        return f"array_first(overlay_nearest('{layer_id}', {field_expr}, max_distance:={dist}))"

    # km along the nearest route (overlay expressions cannot see the new point, so look the route up by id)
    route_km = ("with_variable('rid', array_first(overlay_nearest('%s', $id, max_distance:=100)), "
                "round(line_locate_point(geometry(get_feature_by_id('%s', @rid)), $geometry) / 1000, 1))"
                % (routes_layer_id, routes_layer_id))
    near_chk = {k: nearest(f'"{k}"', checks_layer_id, radius) for k in ("route", "profiel", "km", "omschrijving")}
    near_route = {k: nearest(f'"{k}"', routes_layer_id, 100) for k in ("route", "profiel")}
    near_route["km"] = route_km
    defaults = {
        "uuid": "uuid('WithoutBraces')",
        "datum": "now()",
        "oordeel": "'prima om te lopen'",
        "route": "coalesce(%s, %s)" % (near_chk["route"], near_route["route"]),
        "profiel": "coalesce(%s, %s)" % (near_chk["profiel"], near_route["profiel"]),
        "km": "coalesce(%s, %s)" % (near_chk["km"], near_route["km"]),
        "controlepunt": near_chk["omschrijving"],
    }
    for name, expr in defaults.items():
        layer.setDefaultValueDefinition(f.indexOf(name), QgsDefaultValue(expr))

    cats = []
    for value, colour, shape in CHOICES:
        s = QgsSymbol.defaultSymbol(layer.geometryType())
        sl = s.symbolLayer(0)
        sl.setShape(shape)
        sl.setColor(QColor(colour))
        sl.setStrokeColor(QColor("white" if shape != QgsSimpleMarkerSymbolLayerBase.Cross2 else colour))
        sl.setSize(4.2)
        cats.append(QgsRendererCategory(value, s, value))
    layer.setRenderer(QgsCategorizedSymbolRenderer("oordeel", cats))
    layer.setDisplayExpression("coalesce(\"route\" || ' km ' || format_number(\"km\", 1) || ': ', '') || \"oordeel\"")
