# Relatief hoogtemodel (REM) van de Eem

*Werkversie december 2026. Script en tekst zijn met hulp van AI (Claude) gemaakt en door een mens te controleren voordat het beeld breder gedeeld wordt.*

Een REM toont de hoogte van het land ten opzichte van het waterpeil van de rivier in plaats van ten opzichte van NAP. Kleine hoogteverschillen in het rivierdal vallen dan op: oeverwallen, oude geulen, weteringen en polders die lager liggen dan de rivier.

Gebied: de benedenloop van de Eem van Amersfoort (Koppelpoort) tot het Eemmeer, met 3 km aan weerszijden (RD 146400–157900 × 460400–479300).

## Bronnen

| Data | Bron | Periode / versie | Licentie |
|---|---|---|---|
| Maaiveldhoogte (DTM 0,5 m) | AHN via PDOK WCS, `service.pdok.nl/rws/ahn/wcs/v1_0`, coverage `dtm_05m`, door PDOK herbemonsterd naar 2 m | AHN4, ingewonnen 2020–2022 (volgens de PDOK-beschrijving) | CC0 |
| Eem en overig water (vlakken) | Kadaster, BRT TOP10NL `waterdeel_vlak`, via PDOK OGC API | actuele levering op 17-12-2026 | CC BY 4.0 |

Methode naar de QGIS-handleiding voor REM's van Daniel Coe; inspiratie: de AHN-beelden van Maaike Leenstra.

## Werkwijze

Script `scripts/10_rem_eem.R`, functies in `R/rem.R` (R: terra, sf, httr2, FNN, ragg).

1. **Rivier**: alle TOP10NL-waterdeelvlakken met de naam *Eem* (35 vlakken).
2. **Hoogte**: AHN4 DTM in tegels van 5 km op 2 m.
3. **Waterpeil benaderen**: elke 50 m een punt op de oever en per punt het 5e percentiel van het maaiveld binnen 20 m. Het AHN heeft geen hoogte op het water zelf, dus de laagste oever benadert het peil (799 punten).
4. **Peilvlak**: inverse afstandsweging (12 dichtstbijzijnde punten, macht 2) op een raster van 50 m, bilineair verfijnd naar 2 m.
5. **REM** = maaiveld (kleine gaten van gebouwen en sloten opgevuld) − peilvlak.
6. **Beeld**: kleur op een wortelschaal van −4 tot +6 m, met reliëfschaduw en het water in lichtblauw. Twee stijlen: *boven-onder* (onder het peil aardetinten, erboven blauw) en *blauw* (klassieke REM-stijl).

7. **Alleen de rivier** (`eem_rem_rivier.png`): dezelfde REM, maar alleen wat laag en dicht bij de Eem ligt blijft zichtbaar. De dekking loopt af met de hoogte boven het peil (volledig weg bij +2 m), de diepte eronder (weg bij −3 m) en de afstand tot de Eem (weg bij 800 m); de rest vervaagt naar een donkere achtergrond. Op 4 m per pixel.
8. **Kaartlaag voor de webkaart** (`web/rem.webp` + `web/rem.json`, ca. 0,4 MB): de stijl *boven-onder* in Web Mercator op 10 m, met de Eem zelf doorzichtig en een zachte rand die tussen 1,5 en 3 km van de Eem wegvalt. In de kaart staat hij onder *Lagen* als *Hoogte t.o.v. de Eem (REM)*, standaard uit; aanzetten toont ook een legenda. Stap 08 neemt hem mee in het losse HTML-bestand als de twee bestanden er zijn.

Uitvoer in `output/rem/` (niet in git): `eem_rem_2m.tif`, `eem_rem_waterpeilpunten.gpkg`, `eem_rem_boven-onder.png`, `eem_rem_blauw.png`, `eem_rem_rivier.png`, `eem_rem_web.png`. De eerste run duurt ongeveer 10 minuten; daarna worden de AHN-tegels (`data/raw/ahn_2m/`), de REM en bestaande PNG's hergebruikt. Verwijder een bestand om het opnieuw te maken.

## Kanttekeningen

- Het peil is afgeleid van de oever, niet gemeten. De oeverpunten lopen van −0,9 tot +1,9 m NAP; het hoge eind ligt bij de kades in Amersfoort. Daardoor helt het peilvlak licht, wat in de polders als een zachte kleurovergang te zien is. Een vraag aan Waterschap Vallei en Veluwe kan zijn of er gemeten peilen langs de Eem beschikbaar zijn als beter referentievlak.
- Ver van de Eem (Heuvelrug bij Soest, Flevoland achter de dijk) is het peilvlak doorgetrokken; de kleur zegt daar weinig over de relatie met de rivier.
- Dat grote delen van Eemland onder het Eempeil liggen, past bij bodemdaling in veenweidegebied. Dat is een interpretatie van het beeld, geen meting.
- Een nieuwere AHN-versie op PDOK geeft een iets andere uitkomst.

## Tests

`tests/testthat/test-rem.R` test de functies met kleine testrasters, zonder internet: kleurschaal, legenda, kleuren met doorzichtigheid, interpolatie, oeverpunten, verschil en opvullen. Lokaal: `Rscript -e 'testthat::test_dir("tests/testthat")'`; in GitHub via `.github/workflows/rem-tests.yml` wanneer `R/` of de tests veranderen.
