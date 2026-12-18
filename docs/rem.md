# Relatief hoogtemodel (REM) van de Eem

*Werkversie december 2026. Script en tekst zijn met hulp van AI (Claude) gemaakt en door een mens te controleren voordat het beeld breder gedeeld wordt.*

Een REM toont de hoogte van het land ten opzichte van het waterpeil van de rivier in plaats van ten opzichte van NAP. Kleine hoogteverschillen in het rivierdal vallen dan op: oeverwallen, oude geulen, weteringen en polders die lager liggen dan de rivier.

Twee versies:

- **Stap 10, de Eem** (`scripts/10_rem_eem.R`): de benedenloop van Amersfoort (Koppelpoort) tot het Eemmeer, met 3 km aan weerszijden (RD 146400–157900 × 460400–479300), op 2 m.
- **Stap 11, de Eem en haar beken** (`scripts/11_rem_eemsysteem.R`): alle waterlopen van het Eemsysteem uit `eem_systeem` in `R/config.R` (Valleikanaal, Lunterse Beek, Valkse Beken, Barneveldse Beek, Woudenbergse Grift, Heiligenbergerbeek en andere), met 2 km eromheen (RD 144000–184000 × 438000–479000), op 5 m. Van deze versie is ook de kaartlaag gemaakt.

## Bronnen

| Data | Bron | Periode / versie | Licentie |
|---|---|---|---|
| Maaiveldhoogte (DTM 0,5 m) | AHN via PDOK WCS, `service.pdok.nl/rws/ahn/wcs/v1_0`, coverage `dtm_05m`, door PDOK herbemonsterd naar 2 m | AHN4, ingewonnen 2020–2022 (volgens de PDOK-beschrijving) | CC0 |
| Eem en beken (vlakken en lijnen) | Kadaster, BRT TOP10NL `waterdeel_vlak` en `waterdeel_lijn`, via PDOK OGC API | actuele levering op 17-12-2026 | CC BY 4.0 |

Methode naar de QGIS-handleiding voor REM's van Daniel Coe; inspiratie: de AHN-beelden van Maaike Leenstra.

## Werkwijze

Functies in `R/rem.R` (R: terra, sf, httr2, FNN, ragg, png). Getallen voor stap 10, tussen haakjes stap 11.

1. **Water**: de TOP10NL-waterdeelvlakken met de naam *Eem*, 35 vlakken (stap 11: 420 vlakken en 738 lijnen van het Eemsysteem).
2. **Hoogte**: AHN4 DTM op 2 m in tegels van 5 km (stap 11: 5 m, tegels van 10 km).
3. **Waterpeil benaderen**: punten op de oever (vlakken) of op de beek (lijnen), minstens elke 50 m (stap 11: 100 m) en op de hoekpunten. Per punt het 5e percentiel van het maaiveld binnen 20 m (stap 11: het minimum binnen 15 m, sneller voor het grote gebied). Het AHN heeft geen hoogte op het water zelf, dus de laagste oever benadert het peil (stap 11: 18.326 punten, −1,2 tot +26,4 m NAP).
4. **Peilvlak**: de punten eerst uitgedund tot hooguit één per 50 m (stap 11: 100 m), dan inverse afstandsweging met de 128 dichtstbijzijnde punten (gewijzigde Shepard-weging, macht 1,5) op een raster van 50 m (stap 11: 100 m), bilineair verfijnd. Uitdunnen en deze weging voorkomen dat het peilvlak halverwege tussen twee beken met een verschillend peil verspringt; dat gaf eerst rechte, afgesneden randen in het beeld.
5. **REM** = maaiveld (kleine gaten van gebouwen en sloten opgevuld) − peilvlak.
6. **Beeld**: kleur op een wortelschaal van −4 tot +6 m, met reliëfschaduw en het water in lichtblauw. Twee stijlen: *boven-onder* (onder het peil aardetinten, erboven blauw) en *blauw* (klassieke REM-stijl).

7. **Patroon** (`eem_patroon.png`, `eemsysteem_patroon.png`): geen REM, maar lokaal reliëf, oftewel het maaiveld min het gemiddelde in een straal van 250 m, op een schaal van −0,8 tot +0,8 m. Dit beeld laat de kleine patronen zien die de REM wegdrukt: oude geulen, oeverwallen, dekzandruggen, essen, sloten en verkaveling. Een REM toont vooral meanderpatronen als een rivier door haar eigen afzettingen slingert, zoals de grote rivieren. Het benedenloopgebied van de Eem is veen en klei met strokenverkaveling, dus daar overheersen sloten en percelen.
8. **Alleen de rivier (en beken)** (`eem_rem_rivier.png`, `eemsysteem_rem_rivier.png`): dezelfde REM, maar alleen wat laag en dicht bij het water ligt blijft zichtbaar. De dekking loopt af met de hoogte boven het peil (volledig weg bij +2 m; stap 11: +3 m), de diepte eronder (weg bij −3 m) en de afstand tot het water (weg bij 800 m; stap 11: 700 m). De rest vervaagt naar een donkere achtergrond.
9. **Achtergrond van de webkaart** (stap 11, `web/rem_kaart.webp` + `web/rem_kaart.json`, ca. 1,3 MB): het hele kaartgebied (RD 128000–198000 × 430000–497000) in de stijl *boven-onder* (de kleuren van de A0: bruin lager dan het water, blauw hoger), in Web Mercator op 30 m (ongeveer 18 m in het veld). Buiten het kader van stap 11 komt het maaiveld uit de AHN op 25 m (stap 01) en is het waterpeil doorgetrokken vanaf de dichtstbijzijnde punten; ver van de Eem en de beken zegt de kleur dus alleen globaal iets. Open water is lichtblauw en de rand vervaagt over 1,5 km. Staat standaard uit (sinds december 2026 is de BRT-achtergrondkaart de standaard); aanzetten kan onder *Maaiveldhoogte en waterpeilen*, met een korte uitleg achter de knop *i*.
10. **Kaartlaag voor QField** (stap 11, `web/rem.webp` + `web/rem.json`, ca. 0,4 MB): de stijl *ahn* (laag blauw, hoog roodbruin, het waterpeil lichtgroen) in Web Mercator op 25 m (ongeveer 15 m in het veld). De Eem en de bredere beken zijn doorzichtig en de rand valt zacht weg tussen 1 en 2 km van het water.

Uitvoer in `output/rem/` (niet in git): `eem_rem_2m.tif`, `eem_rem_waterpeilpunten.gpkg`, `eem_rem_boven-onder.png`, `eem_rem_blauw.png`, `eem_patroon.png`, `eem_rem_rivier.png` (stap 10) en `eemsysteem_rem_5m.tif`, `eemsysteem_waterpeilpunten.gpkg`, `eemsysteem_rem_boven-onder.png`, `eemsysteem_patroon.png`, `eemsysteem_rem_rivier.png`, `eemsysteem_rem_web.png` (stap 11). De eerste run duurt per stap 10 tot 20 minuten; daarna worden de AHN-tegels, het opgevulde maaiveld (`data/raw/ahn_2m/`, `data/raw/ahn_5m/`), de oeverpunten en bestaande PNG's hergebruikt. Verwijder een bestand om het opnieuw te maken.

## Kanttekeningen

- Het peil is afgeleid van de oever, niet gemeten. De oeverpunten lopen van −0,9 tot +1,9 m NAP; het hoge eind ligt bij de kades in Amersfoort. Daardoor helt het peilvlak licht, wat in de polders als een zachte kleurovergang te zien is. Een vraag aan Waterschap Vallei en Veluwe kan zijn of er gemeten peilen langs de Eem beschikbaar zijn als beter referentievlak.
- Ver van het water (Heuvelrug, Veluwe, Flevoland achter de dijk, in stap 11 ook de Betuwe en de Rijn aan de zuidrand) is het peilvlak doorgetrokken; de kleur zegt daar weinig over de relatie met de Eem of de beken.
- Het Valleikanaal heeft stuwen. Het geïnterpoleerde peilvlak loopt daar geleidelijk in plaats van in trappen.
- Dat grote delen van Eemland onder het Eempeil liggen, past bij bodemdaling in veenweidegebied. Dat is een interpretatie van het beeld, geen meting.
- Een nieuwere AHN-versie op PDOK geeft een iets andere uitkomst.

## Tests

`tests/testthat/test-rem.R` test de functies met kleine testrasters, zonder internet: kleurschaal, legenda, kleuren met doorzichtigheid, interpolatie (ook zonder sprongen), uitdunnen, lokaal reliëf, oeverpunten langs vlakken en lijnen, verschil en opvullen. Lokaal: `Rscript -e 'testthat::test_dir("tests/testthat")'`; in GitHub via `.github/workflows/rem-tests.yml` wanneer `R/` of de tests veranderen.
