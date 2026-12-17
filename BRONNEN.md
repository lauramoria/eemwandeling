# Bronnen en werkwijze

Waar alle data in deze map vandaan komt en hoe de kaart, de routes, de stopkaartjes en het relatieve hoogtemodel (REM) zijn gemaakt.
Alles is open data en open-source software; er is geen klant- of persoonsdata gebruikt.

*Werkversie december 2026. Routes zijn berekend en niet verkend. Laat de inhoud controleren voordat je hem buiten het kernteam deelt.*

## Databronnen

| Data | Leverancier en dataset | Periode / versie | Licentie | Gebruikt in |
|---|---|---|---|---|
| Waterlopen (lijnen en vlakken), wegen en paden, rwzi-terreinen, plaats- en gebiedsnamen, spoor | Kadaster, BRT **TOP10NL**, via PDOK OGC API (`api.pdok.nl/brt/top10nl/ogc/v1`) | actuele levering op downloaddatum | CC BY 4.0 | stap 01, 02, 10 |
| Hoogte (maaiveld, DTM 0,5 m) | Rijkswaterstaat en partners, **AHN4**, via PDOK WCS (`service.pdok.nl/rws/ahn/wcs/v1_0`, coverage `dtm_05m`) | ingewonnen 2020–2022 (AHN4, volgens PDOK) | CC0 | stap 01 en 04 (herbemonsterd naar 25 m), stap 10 (2 m) |
| Wegdelen en paden (vlakken), controle van de routes | Kadaster, **BGT** `wegdeel`, via PDOK OGC API; alleen objecten zonder `eind_registratie` | actueel op downloaddatum | CC BY 4.0 | stap 03c |
| Padennetwerk en wandelroutes (Klompenpaden, streekpaden) | **OpenStreetMap**-bijdragers, via Overpass API | actueel op downloaddatum | ODbL | stap 02b, 03 |
| Ligging van een stop op adres | PDOK **Locatieserver** | op moment van invoer | CC BY 4.0 | `data/stopplaatsen.csv`, kolom `positie` |
| Namen rwzi's | handmatig, `data/rwzi_namen.csv` (TOP10NL geeft alleen "zuiveringsinstallatie") | | | stap 02 |
| Verhalen, categorie en bron per stop | handmatig, `data/stopplaatsen.csv`, kolom `bron` per stop (literatuur, beheerplannen, werkdocument) | zie bron per stop | | stopkaartjes |
| Routebeschrijving, water en mensen, landschapsnamen | handmatig, `data/*.csv` | | | stap 07, 09 |

Achtergrond voor de inhoud: het werkdocument *Eem: nutriënten en natuur in het stroomgebied van de Eem* (Moria, oktober 2026, niet gepubliceerd). Cijfers daaruit staan niet op de kaart.

## Hoe de kaart en de routes zijn gemaakt (stap 01–09, Python)

1. **Downloaden** (01): TOP10NL per tegel uit de OGC API, AHN als één GeoTIFF van 25 m via WCS.
2. **Basislagen** (02, 02b): waterlopen van het Eemsysteem (namen in `scripts/config.py`), rwzi's, en een padennetwerk uit OpenStreetMap.
3. **Routes** (03): kortste route over het netwerk in volgorde langs alle stops met `via = ja`. Elk stukje pad kost `lengte × padfactor × wandelroutefactor × (1 + trek × min(afstand tot water / 60 m, 12))`. Twee profielen: *dicht bij het water* en *zo veel mogelijk onverhard*.
4. **Controle** (03c): elke 10 m van de route wordt getoetst aan de BGT, zodat per stuk bekend is wat voor pad het is.
5. **Hoogte** (04): AHN opgevuld en alleen in de beekdalen getoond; lengteprofielen per route.
6. **Kaartbestanden** (05–09): GeoPackage, QGIS/QField-project, webkaart (`web/`), één los HTML-bestand (`index.html`, op GitHub Pages) en het routedocument.

De **stopkaartjes** op de webkaart komen rechtstreeks uit `data/stopplaatsen.csv`: naam, verhaal, wat goed gaat, wat er speelt, let op, hoe de positie bepaald is en de bron. Wie een stop wil aanpassen, past alleen dit bestand aan en draait stap 03 t/m 08 opnieuw.

## Relatief hoogtemodel van de Eem (stap 10, R)

`scripts/10_rem_eem.R`, functies in `R/rem.R`. Gebied: de benedenloop van de Eem van Amersfoort (Koppelpoort) tot het Eemmeer, met 3 km aan weerszijden (RD 146400–157900 × 460400–479300).

Een REM toont de hoogte van het land ten opzichte van het waterpeil van de rivier in plaats van ten opzichte van NAP. Zo vallen kleine hoogteverschillen in het rivierdal op, zoals oeverwallen, oude geulen en weteringen. Werkwijze volgens de QGIS-handleiding van Daniel Coe, uitgevoerd in R (terra, sf):

1. **Rivier**: alle TOP10NL-waterdeelvlakken met de naam *Eem*.
2. **Hoogte**: AHN4 DTM 0,5 m via de PDOK-WCS, door PDOK herbemonsterd naar 2 m, in tegels van 5 km.
3. **Waterpeil benaderen**: elke 50 m een punt op de oever, en per punt het 5e percentiel van het maaiveld binnen 20 m. Het AHN heeft geen hoogte op het water zelf, dus de laagste oever is de benadering van het peil.
4. **Waterpeilvlak**: deze punten met inverse afstandsweging (12 dichtstbijzijnde punten, macht 2) geïnterpoleerd op een raster van 50 m en daarna bilineair verfijnd naar 2 m.
5. **REM** = maaiveld (gaten van gebouwen en sloten opgevuld) − waterpeilvlak.
6. **Beeld**: kleuren op een wortelschaal van −4 tot +6 m, met reliëfschaduw en het water in lichtblauw. Twee stijlen: *boven-onder* (land onder het waterpeil in aardetinten, erboven in blauw) en *blauw* (klassieke REM-stijl).

Uitvoer in `output/rem/`: `eem_rem_2m.tif` (REM, GeoTIFF), `eem_rem_waterpeilpunten.gpkg` (de oeverpunten) en twee PNG's.

**Kanttekeningen**

- Het peil is benaderd uit de oever en niet gemeten. De oeverpunten variëren van −0,9 tot +1,9 m NAP; het hoge eind ligt bij de kades in Amersfoort. Daardoor loopt het peilvlak licht schuin en dat is in de polders als een zachte kleurovergang te zien. Gemeten peilen van het waterschap zouden een beter referentievlak geven; dat kan een vraag aan Waterschap Vallei en Veluwe zijn.
- Ver van de Eem (de Heuvelrug bij Soest, Flevoland achter de dijk) is het peilvlak doorgetrokken. Daar zegt de kleur vooral iets over de hoogte ten opzichte van een denkbeeldig verlengd Eempeil.
- Dat grote delen van Eemland onder het waterpeil van de Eem liggen, past bij de bodemdaling van veenweidegebieden. Dat is wel een interpretatie van het beeld en geen meting.
- AHN4 is ingewonnen in 2020–2022; bij een nieuwere AHN-versie op PDOK verandert de uitkomst iets.

## Testen

`tests/testthat/` met de GitHub Action `.github/workflows/tests.yml`, bij elke push naar `main` en elke pull request:

- **Stoptabel**: kolommen aanwezig, unieke id's, geldige route-, `via`- en categoriecodes, elke stop heeft verhaal, positie en bron, ligt in het gebied en de volgorde van de doorgaande stops is uniek per route.
- **Gepubliceerde kaart**: `web/data.json` heeft dezelfde stops op dezelfde plek (binnen 5 m) als de csv, en `index.html` (GitHub Pages) heeft dezelfde stopteksten en bronnen als `web/data.json`. Zo valt op als de pagina niet opnieuw is gebouwd na een wijziging.
- **REM-functies**: kleurschaal, interpolatie, oeverpunten en opvullen, met kleine testrasters zonder internet.

Lokaal draaien: `Rscript -e 'testthat::test_dir("tests/testthat")'`.
