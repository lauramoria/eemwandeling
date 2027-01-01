# Eemwandeling

Interactieve kaart met drie routeopties voor een wandeling langs de beken van de Gelderse Vallei naar de Eem en het Eemmeer, in de stijl van Drinkable Rivers.

- Kaart: https://lauramoria.github.io/eemwandeling/ (GitHub Pages). Als één los bestand, dat ook offline werkt: `output/Eemwandeling_kaart.html` (stap 08, alleen lokaal).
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
| `data/routepunten.csv` | Punten waar een route langs moet zonder dat het een stop is (route, volgorde, RD-coördinaten, toelichting). Volgorde 6.5 ligt tussen stop 6 en 7. Zo loopt de Valkse Beek na de A28 langs de Heiligenbergerbeek de stad in. Optioneel. |
| `data/extra_controlepunten.csv` | Handmatige controlepunten (route, RD-coördinaten, omschrijving), bijvoorbeeld waar geen pad langs de beek ligt. Stap 03 zet ze op de dichtstbijzijnde plek van elke route en rekent de km uit (soort *pad langs beek*). Optioneel. |
| `scripts/` | De stappen 01 t/m 11 als korte R-scripts, en `run_pipeline.R` dat ze op volgorde draait (zie hieronder). |
| `R/` | De R-functies achter de stappen; instellingen in `R/config.R`. |
| `qgis/` | Sjabloon voor het QGIS/QField-project (stap 06). |
| `tests/testthat/` | Tests van de R-functies (pipeline en REM). |
| `tests/compare/` | Vergelijking van twee uitvoermappen (gebruikt bij de omzetting van Python naar R). |
| `output/` | GeoPackage, GeoTIFF's, GPX, CSV en het QGIS/QField-project `Eemwandeling.qgz`. |
| `web/` | Bron van de webkaart: `index.html` (opmaak en knoppen, zonder data) en de databestanden. Stap 08 maakt er één bestand van. |

Routecodes: **L** = Lunterse Beek (start Lunteren), **V** = Valkse Beek (start Wekerom),
**H** = Woudenbergse Grift en Heiligenbergerbeek (start Veenendaal), **E** = gezamenlijk deel langs de Eem.

## Opnieuw maken

Nodig: R (4.2 of nieuwer) en pandoc (voor de .docx; zit ook in RStudio). De R-pakketten staan in `DESCRIPTION`:

```
Rscript -e 'install.packages("pak"); pak::local_install_deps()'
```

Alles in één keer, of losse stappen:

```
Rscript scripts/run_pipeline.R             # stap 00 t/m 09 (zonder downloads ca. 15 min)
Rscript scripts/run_pipeline.R 03 03c 07   # alleen deze stappen
```

| Stap | Code | Wat |
|---|---|---|
| 00 | `scripts/import_veldcontroles.R` | veldcontroles uit QField ophalen uit `../veld/terug` (alleen als die map bestaat; zie *Veldcontroles*) |
| 01 | `R/pdok.R` | PDOK: TOP10NL (OGC API) en AHN (WCS) -> `data/raw` (5-15 min; overgeslagen als de bestanden er al zijn) |
| 02 | `R/layers.R` | basislagen -> `work/lagen.gpkg` |
| 02b | `R/osm.R` | padennetwerk en wandelroutes uit OpenStreetMap (download via Overpass als de bestanden ontbreken) |
| 03 | `R/routes.R` | routes langs het water door de stopplaatsen -> GPX + vergelijking |
| 03c | `R/bgt.R` | elke 10 m van de route getoetst aan de BGT -> soort pad per stuk (BGT-download ca. 18 min) |
| 04 | `R/elevation.R` | AHN opvullen, hoogte alleen in de beekdalen, lengteprofielen |
| 05 | `R/geopackage.R` | alles in `output/Eemwandeling_kaartlagen.gpkg` (ca. 5 min) |
| 06 | `R/qgis.R` | QGIS/QField-project `output/Eemwandeling.qgz` uit het sjabloon `qgis/Eemwandeling.qgs` |
| 07 | `R/webmap.R` | data voor de webkaart (`web/`) |
| 08 | `scripts/08_standalone_html.R` | één los HTML-bestand: `output/Eemwandeling_kaart.html` |
| 09 | `R/document.R` | routedocument: `output/Eemwandeling_routeopties.md` en `.docx` |
| 10 | `scripts/10_rem_eem.R` | relatief hoogtemodel (REM) van de Eem, Amersfoort-Eemmeer, 2 m -> `output/rem/` |
| 11 | `scripts/11_rem_eemsysteem.R` | REM van de Eem en alle beken, 5 m -> `output/rem/` en kaartlaag `web/rem.webp` |
| 12 | `scripts/12_waterkwaliteit_wkp.R` | metingen (N, P, nitraat, fosfaat, E. coli, imidacloprid) uit het Waterkwaliteitsportaal bij de stops, naast de KRW-doelen -> `output/waterkwaliteit/` (eerste keer ca. 5 min downloaden) |
| 13 | `R/print.R` | kaarten om te printen -> `output/print/`: wandelkaart op A4 (overzicht en bladen op 1:25.000 met km-punten en stops, op de BRT-achtergrondkaart), A0-kaart op de REM, een A0-kaart op de grijze topografische kaart om op te schrijven en een vergelijking van de achtergronden AHN, REM en patroon. Eén kaart of een andere achtergrond: in R `source("R/load.R"); step_print(eem_config(), "a0", background = "ahn")`. Stap 11 moet eerst gedraaid zijn |
| 15 | `scripts/15_ahn_webkaart.R` | hoogtekaart (AHN, m NAP) in de bekende AHN-kleuren als optionele laag van de webkaart -> `web/ahn_kaart.webp` + `.json` (ca. 1 min; gebruikt de AHN van stap 04 of 01 als die er is) |
| 16 | `scripts/16_waterkwaliteit_tijdreeksen.R` | tijdreeksen per meetpunt bij de stops (doorzicht, waterdiepte, P, N, N/P, ijzer, sulfaat, chloride, calcium, EGV, ammonium, chlorofyl-a, kroos) uit het Waterkwaliteitsportaal, waterschap en Rijkswaterstaat (Eemmeer), als optionele laag van de webkaart -> `web/wkp_reeksen.json` (eerste keer ca. 10 min downloaden) |
| 17 | `scripts/17_waterplanten_wkp.R` | waterplanten per meetpunt van stap 16: aantal soorten per kwaliteitsklasse van de KRW-soortenlijst van het watertype (emers, ondergedoken, drijvend) en de bedekking, in dezelfde kaartlaag -> `web/wkp_waterplanten.json` |
| 18 | `scripts/18_macrofauna_wkp.R` | macrofauna per meetpunt van stap 16: aandeel van de taxa per voorkeur voor stroming, saprobie, trofie, zuurgraad en substraat (EBEO-dataset), in dezelfde kaartlaag -> `web/wkp_macrofauna.json` |
| 19 | `scripts/19_toxische_druk_mspaf.R` | toxische druk van stofmengsels (msPAF) per meetpunt en jaar volgens het chemiespoor van de sleutelfactor Toxiciteit, in vijf verontreinigingsklassen -> `web/wkp_mspaf.json` |
| 20 | `scripts/20_onderweg.R` | pagina voor wandelaars (`web/onderweg/`): eigen locatie, gelopen route opnemen en opmerkingen op de kaart -> `output/onderweg/`, op de site onder `/onderweg/`. Alles blijft op de telefoon; de wandelaar deelt zelf een bestand. Dat bestand is te openen op `/onderweg/#bekijk` en daar als GPX te bewaren. **Gelopen routes en opmerkingen zijn persoonsgegevens: niet in deze repository zetten.** |

Stap 10 en 11 draaien alleen als je ze noemt (`run_pipeline.R 10 11`), want ze halen AHN op 0,5 m op en duren elk
ongeveer 10 minuten. Stap 12 draait ook alleen als je hem noemt (`run_pipeline.R 12`); hij staat los van de kaart. Stap 13 (printkaarten) draait ook alleen als je hem noemt.

Stap 06 vult geen QGIS-opmaak meer in vanuit code: het sjabloon `qgis/Eemwandeling.qgs` verwijst naar de bestanden
in `output/` met relatieve paden. Pas de opmaak aan in QGIS en sla het sjabloon opnieuw op in `qgis/` om hem te
bewaren.

De Python-scripts (`scripts/*.py`, `scripts/config.py`) zijn de oorspronkelijke versie en geven dezelfde uitkomst;
ze verdwijnen in een volgende stap. Bekende kleine verschillen: zie de beschrijving van de pull request die R
invoerde.

Werkwijze en bronnen van het relatieve hoogtemodel: zie [docs/rem.md](docs/rem.md).
Werkwijze en bronnen van de waterkwaliteit bij de stops: zie [docs/waterkwaliteit.md](docs/waterkwaliteit.md).

Instellingen (gebied, routevoorkeuren, breedte van de hoogtestrook) staan in `R/config.R`.

Tests: `Rscript -e 'testthat::test_dir("tests/testthat")'` (draait ook in de Action `r-tests.yml`).

### Automatische controle en publicatie (GitHub Actions)
Bij elke push en pull request draait `.github/workflows/kaart.yml`:
1. `Rscript tests/check_data.R` controleert de tabellen in `data/` (unieke id's, `via` ja/nee, coördinaten binnen het
   kaartgebied, bron ingevuld) en of de stops in `web/data.json` overeenkomen met `data/stopplaatsen.csv`.
2. Stap 08 (`scripts/08_standalone_html.R`) bouwt het losse HTML-bestand uit `web/`.
3. Alleen op `main`: het resultaat wordt op GitHub Pages gezet.
4. `scripts/export_veld_en_word.R` maakt uit `web/data.json` de veldbestanden: `Eemwandeling_QField.zip`
   (GeoPackage met routes, stops, controlepunten, eerdere veldcontroles en bronnen, plus een lege laag `veldcontroles`), een GPX per route
   en profiel (`Eemwandeling_route_*`) en per driedaagse route (`Eemwandeling_drie_dagen_*`), en `Eemwandeling_routeopties.docx`. Bij een pull request staan ze onder *Artifacts* van de run;
   op `main` vervangen ze de bestanden van de release
   [veld-nieuwste](https://github.com/lauramoria/eemwandeling/releases/tag/veld-nieuwste).
   Lokaal: `Rscript scripts/export_veld_en_word.R release` (R met sf en jsonlite, plus pandoc).

De printkaarten maakt de Action niet: stap 13 heeft de grote bestanden in `work/`, `data/raw/` en `output/rem/` nodig. Draai die lokaal
en kopieer de PDF's uit `output/print/` daarna naar `print/`; de Action zet ze op https://lauramoria.github.io/eemwandeling/print/,
waar de webkaart naar linkt. Doe dat na elke wijziging van de routes, stops of dagindeling.

Stap 01 t/m 07 blijven lokaal (`Rscript scripts/run_pipeline.R`): draai ze, commit `web/` en de Action doet de rest. Eenmalig instellen:
*Settings > Pages > Source: GitHub Actions*.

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
  Dubbelklikken opent het in de browser, ook zonder internet. Alleen de achtergrondkaart (BRT: water, plaatsen, wegen, straten) heeft internet nodig; zonder internet blijven de eigen beken, wegen en namen zichtbaar. Delen per mail, Teams, OneDrive/SharePoint of USB-stick.
  Let op: SharePoint en Teams tonen HTML vaak niet in de browser maar laten het downloaden; daarna gewoon openen.
- **Als website**: zet de map `web/` (of alleen `Eemwandeling_kaart.html`) op een webserver, bijvoorbeeld GitHub Pages
  of de website van een van de partners. Dan is er één link voor iedereen. Openbaar = iedereen kan het zien: er staan
  geen persoonsgegevens in, maar laat de inhoud eerst controleren.
- **Zelf in QGIS**: de plugin *qgis2web* zet het QGIS-project om naar een interactieve webkaart (Leaflet/OpenLayers),
  zonder programmeren.
- **Onderweg controleren en aantekeningen maken**: QField (zie hieronder).

## Veldcontroles: route controleren in QGIS en QField

Op de telefoon vul je controles in op de punten van **Te controleren**; in QGIS op de laptop op de laag
**Veldcontroles (bewerkbaar)**. Alles komt samen in `data/veldcontroles/`, buiten
`output/`, dus een nieuwe run van de pipeline gooit niets weg. Per punt kies je een oordeel:
*prima om te lopen*, *alternatieve route zoeken*, *niet begaanbaar*, *geen toegang (privé)*, *nog niet bekeken* of
*opmerking*, met eventueel een opmerking en een foto. Route, profiel, km en het controlepunt vult het formulier zelf
in (dichtstbijzijnde controlepunt binnen 30 m, anders de dichtstbijzijnde route).

**Wat de pipeline ermee doet** (stap 03, bij de volgende run):
- *alternatieve route zoeken*, *niet begaanbaar* en *geen toegang (privé)*: het dichtstbijzijnde pad (binnen 30 m)
  wordt 1000 keer zo duur, dus de route zoekt een andere weg.
- *prima om te lopen*: het controlepunt verdwijnt van de lijst *Te controleren*.
- Geldt alleen het nieuwste oordeel op een plek: een latere *prima om te lopen* heft een blokkade weer op.
- De andere controlepunten krijgen het oordeel en de datum mee (kolommen `veldoordeel`, `velddatum`; ook in de
  popup op de webkaart).
- `data/veldcontroles_status.csv` krijgt per controle alleen oordeel, datum, plek en route-km. Dat bestand gaat mee
  in de repo, zodat het QField-pakket uit de release je eerdere controles toont. Opmerkingen en foto's blijven in
  `data/veldcontroles/` op je eigen computer (die map staat in `.gitignore`), omdat daar iets over boeren, bewoners
  of privéterrein in kan staan.

**In QGIS (laptop)**: open `output/Eemwandeling.qgz`.
1. Navigeren langs de punten: rechtsklik op *Controlepunten (veldverkenning)* > *Open attribuuttabel*. De tabel staat
   op volgorde van profiel, route en km. Schakel rechtsonder naar de formulierweergave en zet de knop
   voor automatisch zoomen naar het huidige object aan; met de pijltjes loop je de punten één voor één af.
2. Invullen: selecteer *Veldcontroles (bewerkbaar)*, zet bewerken aan (potlood), *Puntobject toevoegen* en klik op
   het punt. Snappen op controlepunten en routes staat aan. Kies het oordeel en sla op.

**In QField (telefoon)**: installeer QField (gratis, Android/iOS) en haal het pakket op: *Import URL*, en scan deze
QR-code of plak de link https://github.com/lauramoria/eemwandeling/releases/download/veld-nieuwste/Eemwandeling_QField.zip.
1. Navigeren: zoek met het vergrootglas op bijvoorbeeld `km 12`, of tik op *Te controleren* in de lagenlijst
   voor alle punten. Roze driehoek = nog te controleren, groen = er ligt al een veldcontrole. Delen routes een
   plek, dan staat die er één keer op; *Zelfde plek op* noemt de andere routes.
2. Invullen: tik op een roze driehoek, tik op het potlood in het formulier en kies het oordeel. Vul eventueel een
   opmerking in of maak een foto, en sla op. Je hoeft geen nieuw punt te zetten; de datum komt er vanzelf bij.
3. Alleen voor een plek zonder driehoek: kies de laag *Eigen punt toevoegen*, zet bewerken aan (potlood), schuif de
   kaart tot het kruisje goed staat en tik op +. Springt de kaart naar je eigen positie, zet dan eerst het
   vastzetten van het kruisje op je GPS-positie uit.

**Terug naar de laptop en de repo** (zonder QFieldCloud):
1. In QField: *Open lokaal bestand*, open het menu (⋮) bij de projectmap en kies *versturen/delen* (de naam
   verschilt per QField-versie). Deel de hele map (zip) naar Google Drive, map `DrinkbareEem/veld/terug`
   (naast de map `eemwandeling` met de repo).
2. Op de laptop: `Rscript scripts/import_veldcontroles.R` (of een andere map als argument). Het script pakt zips
   uit, leest elke `.gpkg` (ingevulde punten in `te_controleren`, eigen punten in `veldcontroles`, en ook de oudere
   lagen `aantekeningen` en `veldcontrole`), telt dezelfde controle één keer, zet opmerkingen en foto's in
   `data/veldcontroles/` en schrijft
   oordeel, datum, plek en route-km naar `data/veldcontroles_status.csv`. `run_pipeline.R` doet dit ook zelf als
   stap 00 wanneer `../veld/terug` bestaat.
3. Draai de pipeline (`Rscript scripts/run_pipeline.R 00 03 03c 04 05 06 07 08`), zodat de routes en de lijst
   *Te controleren* de controles meenemen.
4. Commit en push `data/veldcontroles_status.csv` en `web/`. Opmerkingen en foto's gaan niet mee naar GitHub.

<img src="docs/qfield_qr.png" alt="QR-code met de downloadlink van Eemwandeling_QField.zip" width="180">

Het QField-pakket (`Eemwandeling_QField.zip` in de release
[veld-nieuwste](https://github.com/lauramoria/eemwandeling/releases/tag/veld-nieuwste)) heeft opmaak, de REM-laag,
de BRT-achtergrondkaart (online, zonder bereik niet zichtbaar), de lijst *Te controleren* (met de stukken van 100 m of langer die niet in de BGT
staan, en uitleg daarbij), de eerdere veldcontroles en
een lege laag voor eigen punten; het wordt in de Action gebouwd met `scripts/export_qfield_project.py` (PyQGIS).

Alleen navigeren kan ook met elke wandelapp die GPX leest (bijv. OsmAnd, Organic Maps): gebruik `output/*.gpx`
of de GPX-bestanden uit de release.

## Bronnen en licenties
- BRT TOP10NL en BRT Achtergrondkaart: Kadaster via PDOK, CC BY 4.0.
- BGT: bronhouders via PDOK, CC0 1.0.
- Paden en wandelroutes: © OpenStreetMap-bijdragers, ODbL.
- Letters webkaart: Cormorant Garamond, SIL Open Font License (`web/lib/fonts`).
- Routes van ongeveer 40 km in drie dagen, twee stops per dag: voorstel, `data/dagindeling.csv` (van stop tot stop, of vanaf een startpunt uit `data/startpunten.csv`; de lengtes worden berekend in `R/days.R`). Wandelkaarten ervan: `step_print(what = "drie_dagen")`, bestanden `Eemwandeling_wandelkaart_<route>_drie_dagen.pdf`.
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
