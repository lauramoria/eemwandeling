# Eemwandeling

Interactieve kaart met drie routeopties voor een wandeling langs de beken van de Gelderse Vallei naar de Eem en het Eemmeer, in de stijl van Drinkable Rivers.

- Kaart: `index.html` (één los bestand, werkt ook offline). Online via GitHub Pages: https://lauramoria.github.io/eemwandeling/
- Alle routes en stops zijn een eerste idee en optioneel; routes zijn berekend, niet verkend.
- Bronnen: TOP10NL (Kadaster, CC BY 4.0), BGT en AHN (CC0) via PDOK; paden en wandelroutes © OpenStreetMap-bijdragers (ODbL). Bronnen per stop staan in de stopkaartjes.

---

# Eemwandeling – kaart, routes en stopplaatsen

Alles in deze map is opnieuw te maken met open data en open-source software (R en QGIS), zonder AI.
Kaartlagen in RD New (EPSG:28992).

## Wat zit erin

| Map | Inhoud |
|---|---|
| `data/stopplaatsen.csv` | De stopplaatsen: id, route, volgorde, `via` (ja = de route loopt erlangs, nee = zijsprong), categorie, verhaal, RD-coördinaten, hoe de positie bepaald is, en bron. **Dit bestand bepaalt de routes**: pas het aan en draai de scripts opnieuw. |
| `data/rwzi_namen.csv` | Namen van de rwzi's (TOP10NL geeft alleen "zuiveringsinstallatie"). |
| `data/route_beschrijving.csv` | Per route: waarom deze route en waarom niet (kolommen `sterk` en `minder`, handmatige tekst). |
| `data/bronnen.csv` | Alle bronnen van kaart en stopteksten (42), per onderwerp: titel, uitgever, jaar, link, bij welke stops of kaartlaag gebruikt, en bij de nutriënten- en natuurrapporten wat is overgenomen en hoe het is bewerkt. Op de kaart als laag *Bronnen per stop* (standaard uit) en als sectie *Bronnen*. |
| `data/water_en_mensen.csv` | Roeivereniging, kano-/bootverhuur, fietsboot (adres, bron). |
| `scripts/` | De stappen 01 t/m 11 als korte R-scripts, en `run_pipeline.R` dat ze op volgorde draait (zie hieronder). |
| `R/` | De R-functies achter de stappen; instellingen in `R/config.R`. |
| `qgis/` | Sjabloon voor het QGIS/QField-project (stap 06). |
| `tests/testthat/` | Tests van de R-functies (pipeline en REM). |
| `tests/compare/` | Vergelijking van twee uitvoermappen (gebruikt bij de omzetting van Python naar R). |
| `output/` | GeoPackage, GeoTIFF's, GPX, CSV en het QGIS/QField-project `Eemwandeling.qgz`. |
| `web/` | Interactieve webkaart (index.html + data). |

Routecodes: **L** = Lunterse Beek (start Lunteren), **V** = Valkse Beek (start Wekerom),
**H** = Woudenbergse Grift en Heiligenbergerbeek (start Veenendaal), **E** = gezamenlijk deel langs de Eem.

## Opnieuw maken

Nodig: R (4.2 of nieuwer) en pandoc (voor de .docx; zit ook in RStudio). De R-pakketten staan in `DESCRIPTION`:

```
Rscript -e 'install.packages("pak"); pak::local_install_deps()'
```

Alles in één keer, of losse stappen:

```
Rscript scripts/run_pipeline.R             # stap 01 t/m 09 (zonder downloads ca. 15 min)
Rscript scripts/run_pipeline.R 03 03c 07   # alleen deze stappen
```

| Stap | Script | Wat |
|---|---|---|
| 01 | `01_download_pdok.R` | PDOK: TOP10NL (OGC API) en AHN (WCS) -> `data/raw` (5-15 min; overgeslagen als de bestanden er al zijn) |
| 02 | `02_lagen.R` | basislagen -> `work/lagen.gpkg` |
| 02b | `02b_osm_netwerk.R` | padennetwerk en wandelroutes uit OpenStreetMap (download via Overpass als de bestanden ontbreken) |
| 03 | `03_routes.R` | routes langs het water door de stopplaatsen -> GPX + vergelijking |
| 03c | `03c_bgt_controle.R` | elke 10 m van de route getoetst aan de BGT -> soort pad per stuk (BGT-download ca. 18 min) |
| 04 | `04_hoogte.R` | AHN opvullen, hoogte alleen in de beekdalen, lengteprofielen |
| 05 | `05_geopackage.R` | alles in `output/Eemwandeling_kaartlagen.gpkg` (ca. 5 min) |
| 06 | `06_qgis_project.R` | QGIS/QField-project `output/Eemwandeling.qgz` uit het sjabloon `qgis/Eemwandeling.qgs` |
| 07 | `07_webkaart.R` | data voor de webkaart (`web/`) |
| 08 | `08_standalone_html.R` | één los HTML-bestand: `output/Eemwandeling_kaart.html` |
| 09 | `09_document.R` | routedocument: `output/Eemwandeling_routeopties.md` en `.docx` |
| 10 | `10_rem_eem.R` | relatief hoogtemodel (REM) van de Eem, Amersfoort-Eemmeer, 2 m -> `output/rem/` |
| 11 | `11_rem_eemsysteem.R` | REM van de Eem en alle beken, 5 m -> `output/rem/` en kaartlaag `web/rem.webp` |

Stap 10 en 11 draaien alleen als je ze noemt (`run_pipeline.R 10 11`), want ze halen AHN op 0,5 m op en duren elk
ongeveer 10 minuten. Elk script kan ook los: `Rscript scripts/03_routes.R`.

Stap 06 vult geen QGIS-opmaak meer in vanuit code: het sjabloon `qgis/Eemwandeling.qgs` verwijst naar de bestanden
in `output/` met relatieve paden. Pas de opmaak aan in QGIS en sla het sjabloon opnieuw op in `qgis/` om hem te
bewaren.

De Python-scripts (`scripts/*.py`, `scripts/config.py`) zijn de oorspronkelijke versie en geven dezelfde uitkomst;
ze verdwijnen in een volgende stap. Bekende kleine verschillen: zie de beschrijving van de pull request die R
invoerde.

Werkwijze en bronnen van het relatieve hoogtemodel: zie [docs/rem.md](docs/rem.md).

Instellingen (gebied, routevoorkeuren, breedte van de hoogtestrook) staan in `R/config.R`.

Tests: `Rscript -e 'testthat::test_dir("tests/testthat")'` (draait ook in de Action `r-tests.yml`).

### Automatische controle en publicatie (GitHub Actions)
Bij elke push en pull request draait `.github/workflows/kaart.yml`:
1. `Rscript tests/check_data.R` controleert de tabellen in `data/` (unieke id's, `via` ja/nee, coördinaten binnen het
   kaartgebied, bron ingevuld) en of de stops in `web/data.json` overeenkomen met `data/stopplaatsen.csv`.
2. Stap 08 (`scripts/08_standalone_html.R`) bouwt het losse HTML-bestand uit `web/`.
3. Alleen op `main`: het resultaat wordt op GitHub Pages gezet.
4. `scripts/export_veld_en_word.R` maakt uit `web/data.json` de veldbestanden: `Eemwandeling_QField.zip`
   (GeoPackage met routes, stops, controlepunten, bronnen en een lege laag `aantekeningen`), een GPX per route
   en profiel, en `Eemwandeling_routeopties.docx`. Bij een pull request staan ze onder *Artifacts* van de run;
   op `main` vervangen ze de bestanden van de release
   [veld-nieuwste](https://github.com/lauramoria/eemwandeling/releases/tag/veld-nieuwste).
   Lokaal: `Rscript scripts/export_veld_en_word.R release` (R met sf en jsonlite, plus pandoc).

Stap 01 t/m 07 blijven lokaal (`Rscript scripts/run_pipeline.R`): draai ze, commit `web/` en de Action doet de rest. Eenmalig instellen:
*Settings > Pages > Source: GitHub Actions*. Daarna is de `index.html` in de root niet meer nodig.

### Downloads buiten stap 01
Stap 02b en 03c halen deze bestanden zelf op als ze ontbreken (geen sleutel nodig). Lukt Overpass niet (de server
weigert soms verbindingen), haal ze dan met een browser op en zet ze in `data/raw/osm/` en `data/raw/bgt/`:
- `eem_osm_paden.json`: Overpass API (overpass-api.de), alle `highway`-lijnen binnen 1,5 km van de routes,
  met `convert` naar id, geometrie, highway, surface, tracktype, foot, access, bicycle, name.
- `eem_osm_wandelroutes.json`: Overpass, `relation[route=hiking][network~"lwn|rwn|nwn"](51.94,5.28,52.33,5.78); out geom;`.
  Klompenpaden zijn herkenbaar aan `operator = Klompenpaden (...)`. De Klompenpaden-website zelf biedt geen GPX.
- `eem_bgt_wegdeel.json`: PDOK OGC API BGT, collectie `wegdeel`, in tegels van 0,006 graad langs de routes;
  alleen objecten zonder `eind_registratie`.

### Hoe de route wordt berekend
Het netwerk is OpenStreetMap (`network_layer` in `R/config.R`; `"wegen"` gebruikt TOP10NL). OSM heeft veel meer kleine
paden dan TOP10NL (de topografische kaart van het Kadaster, 1:10.000). De BGT (Basisregistratie Grootschalige
Topografie) is nog nauwkeuriger, maar bestaat uit vlakken in plaats van lijnen, zodat je er niet direct over kunt
routeren; daarom wordt elke berekende route achteraf elke 10 m aan de BGT getoetst (stap 03c).
Elk stukje pad kost
`lengte × padfactor × wandelroutefactor × (1 + trek × min(afstand tot het water / 60 m, 12))`.
Twee profielen (`profiles` in `R/config.R`): *dicht bij het water* en *zo veel mogelijk onverhard*. Gemarkeerde
wandelroutes (Klompenpaden, streekpaden) krijgen korting (factor 0,85 resp. 0,75). De route loopt in volgorde
langs alle stops met `via = ja`.

## Interactief delen zonder artifact

- **Eén HTML-bestand** (`output/Eemwandeling_kaart.html`, ca. 2,5 MB): kaart, data, hoogtekaart en Leaflet zitten erin.
  Dubbelklikken opent het in de browser, ook zonder internet. Delen per mail, Teams, OneDrive/SharePoint of USB-stick.
  Let op: SharePoint en Teams tonen HTML vaak niet in de browser maar laten het downloaden; daarna gewoon openen.
- **Als website**: zet de map `web/` (of alleen `Eemwandeling_kaart.html`) op een webserver, bijvoorbeeld GitHub Pages
  of de website van een van de partners. Dan is er één link voor iedereen. Openbaar = iedereen kan het zien: er staan
  geen persoonsgegevens in, maar laat de inhoud eerst controleren.
- **Zelf in QGIS**: de plugin *qgis2web* zet het QGIS-project om naar een interactieve webkaart (Leaflet/OpenLayers),
  zonder programmeren.
- **Onderweg met aantekeningen**: QField (zie hieronder).

## Op de telefoon, met aantekeningen (QField)

1. Installeer **QField** (gratis, open source; Android/iOS).
2. Kopieer de hele map `output/` naar de telefoon (kabel, of via QFieldCloud met de QFieldSync-plugin in QGIS).
3. Open `Eemwandeling.qgz` in QField.
4. Laag **Aantekeningen (bewerkbaar)**: punt toevoegen met titel, notitie, categorie en foto. Datum wordt automatisch ingevuld.
5. De achtergrondkaart (BRT Achtergrondkaart van PDOK) heeft internet nodig. Zonder bereik: zet de laag
   *Wegen en paden (OpenStreetMap, offline)* aan.
6. Terug op kantoor: de aantekeningen staan in `Eemwandeling_kaartlagen.gpkg`, laag `aantekeningen`.

Zonder QGIS: download `Eemwandeling_QField.zip` uit de release
[veld-nieuwste](https://github.com/lauramoria/eemwandeling/releases/tag/veld-nieuwste), pak hem uit op de
telefoon en open `Eemwandeling.qgs` in QField. Het pakket heeft opmaak, de REM-laag, de BRT-achtergrondkaart (online)
en een afvinklijst *Te controleren*; het wordt in de Action gebouwd met `scripts/export_qfield_project.py` (PyQGIS).
Of direct in QField: *Import URL*, en scan deze QR-code (of plak de link https://github.com/lauramoria/eemwandeling/releases/download/veld-nieuwste/Eemwandeling_QField.zip):

<img src="docs/qfield_qr.png" alt="QR-code met de downloadlink van Eemwandeling_QField.zip" width="180">

Alleen navigeren kan ook met elke wandelapp die GPX leest (bijv. OsmAnd, Organic Maps): gebruik `output/*.gpx`
of de GPX-bestanden uit de release.

## Bronnen en licenties
- BRT TOP10NL en BRT Achtergrondkaart: Kadaster via PDOK, CC BY 4.0.
- BGT: bronhouders via PDOK, CC0 1.0.
- Paden en wandelroutes: © OpenStreetMap-bijdragers, ODbL.
- Letters webkaart: Cormorant Garamond, SIL Open Font License (`web/lib/fonts`).
- Landschapsnamen (Gelderse Vallei, Eemland, ...): handmatig geplaatst, `data/landschapsnamen.csv`.
- AHN: Rijkswaterstaat/Het Waterschapshuis via PDOK, CC0.
- Teksten en bronnen per stop: zie `data/stopplaatsen.csv`.

## Kanttekeningen
- Routes zijn berekend, niet verkend: toegankelijkheid, afsluitingen en oversteken in het veld controleren.
- Posities met "bij benadering" zijn niet ter plekke gecontroleerd.
- Klompenpaden komen uit OpenStreetMap (door vrijwilligers ingetekend); de officiële route kan afwijken of
  tijdelijk verlegd zijn (bijv. broedseizoen). Kijk in de Klompenpaden-app voor de actuele route.
- In OSM ontbreekt bij veel paden de verharding; de BGT-toets (laag *Route volgens BGT*) laat zien wat de BGT zegt.
  Gele stukken staan niet als pad in de BGT: daar vooral in het veld kijken of het pad bestaat en open is.
- Werkversie, gemaakt met hulp van AI; laat inhoud en routes nakijken voordat je ze extern deelt.
- Stap 01 is opgebouwd uit dezelfde PDOK-verzoeken waarmee de data voor deze versie is opgehaald, maar het script zelf is
  nog niet in deze vorm gedraaid. Stap 02 t/m 09 zijn wel gedraaid (06 met QGIS 3.40).
- Werkwijze, alle bronnen en het gebruik van AI staan in [docs/BRONNEN.md](docs/BRONNEN.md).
