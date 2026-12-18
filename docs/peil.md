# Peilgebieden en streefpeilen (stap 14)

Optionele laag op de webkaart, standaard uit: de peilgebieden van Waterschap
Vallei en Veluwe in en rond het stroomgebied van de Eem, gekleurd naar het
maxpeil (m NAP, `WS_MAX_PEIL`). Klik op een gebied voor het maxpeil, het
minpeil als dat anders is, en of het peil in een peilenplan of peilbesluit staat.
Onder- en bovengrens staan in `output/peil/peilgebieden.gpkg` en `web/peil.json`.

Draaien: `Rscript scripts/14_peilgebieden.R arcgis` (met streefpeilen; zo is `web/peil.json` op 18-12-2026 gemaakt: 1.113 peilvakken, 1.026 met peil, maximaal streefpeil -1,76 tot 25,50 m NAP) of
`Rscript scripts/14_peilgebieden.R pdok` (alleen de gebieden). Het script
schrijft `web/peil.json`; stap 08 neemt dat bestand mee in de losse HTML.

## Bronnen (gecontroleerd 18 december 2026)

| Bron | Inhoud | Actualiteit | Licentie |
| --- | --- | --- | --- |
| PDOK, *Waterschappen Waterbeheergebieden IMWA*, collectie `peilbesluitgebied` | ca. 1.400 peilbesluitgebieden van Vallei en Veluwe in het kaartvlak, meestal genoemd naar de stuw (`GPG_...`). Geen peilwaarden. De collectie `peilgebied` bevat voor dit waterschap niets, alleen gebieden van De Stichtse Rijnlanden, Zuiderzeeland en AGV aan de rand. | geregistreerd 21-10-2025 | CC BY-SA 4.0 (licentielink van de OGC API) |
| ArcGIS-laag *Peilvakken* van Waterschap Vallei en Veluwe | peilvakken (een gebied per regelend kunstwerk) met `WS_MIN_PEIL` en `WS_MAX_PEIL` (minimum- en maximumstreefpeil), `WS_ONDERGRENSPEIL` en `WS_BOVENGRENSPEIL`, `WS_MARGE_BENEDEN`/`WS_MARGE_BOVEN` (meestal 0,05 m) en `WS_TYPEPEILVAK` (peilenplan of peilbesluit). Geen zomer- of winterpeil en geen veld voor flexibel of natuurlijk peil. | laatst bewerkt 4 april 2025; publicatiedatum in de metadata 31-03-2022; actualiteit volgens de metadata "onbekend" | geen open licentie vermeld, alleen "Waterschap Vallei en Veluwe" |

## Aannames en onzekerheden

- De laag heeft geen zomer- en winterpeil, alleen een minimum en een maximum.
  De kaart noemt daarom gewoon maxpeil (en minpeil), en kleurt naar het maxpeil.
  In het Eemgebied (18-12-2026) hebben 772 van de 1.175 vakken een gelijk
  minimum en maximum, 275 een verschil (tot 0,65 m) en 97 geen peil. Wat een
  verschil betekent (zomer/winter, flexibel peil of iets anders) staat niet in
  de laag; het peilbesluit van het gebied (bijv. Peilbesluit Eemland) geeft
  dat. Navragen bij het waterschap. Deltares' `nlmod` leest max als zomer en min
  als winter, maar dat is een aanname.
- Vrij afwaterende of natuurlijke gebieden zijn in de laag niet als zodanig
  herkenbaar; vakken zonder peil kunnen dat zijn.
- Waarden 999 of -999, en waarden buiten -5 tot 60 m NAP, worden als onbekend
  behandeld.
- Een streefpeil is het peil dat het waterschap nastreeft, geen gemeten
  waterstand. De begrenzing is indicatief (metadata van het waterschap).
- Gemeten waterstanden: er zijn geen open meetreeksen van het waterschap
  gevonden. Rijkswaterstaat meet wel het peil van het Eemmeer (Waterinfo).

## Haalbaarheid: de REM bouwen op streefpeilen (nog niet gebouwd)

Op dit moment wordt het waterpeil van de REM (stap 10 en 11) benaderd uit de
laagste oever in AHN4. Met de peilvakken kan het peilvlak in plaats daarvan
per peilvak het streefpeil krijgen: dat geeft trappen bij de stuwen, met een
variant voor het minimum en een voor het maximum. Dit lijkt haalbaar voor het gestuwde deel van de
beken. Aandachtspunten:

- Er zijn streefpeilen per peilvak nodig, dus de ArcGIS-laag (zie de licentie hierboven).
- Peilvakken zonder peil, en het ongestuwde deel van de Eem (peil afhankelijk van het
  Eemmeer, ongeveer -0,2 tot -0,1 m NAP (te controleren), en van de afvoer), moeten worden aangevuld uit de
  oevermethode of uit metingen van Rijkswaterstaat.
- In het vrij afstromende deel van de beken ligt het water boven het
  streefpeil van de stuw, dus daar blijft de oevermethode nauwkeuriger.
