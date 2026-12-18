# Peilgebieden en streefpeilen (stap 14)

Optionele laag op de webkaart, standaard uit: de peilgebieden van Waterschap
Vallei en Veluwe in en rond het stroomgebied van de Eem, gekleurd naar het
zomerpeil (m NAP). Klik op een gebied voor het zomer- en winterpeil.

Draaien: `Rscript scripts/14_peilgebieden.R arcgis` (met streefpeilen; zo is `web/peil.json` op 18-12-2026 gemaakt: 1.113 peilvakken, 1.026 met peil, zomerpeil -1,76 tot 25,50 m NAP) of
`Rscript scripts/14_peilgebieden.R pdok` (alleen de gebieden). Het script
schrijft `web/peil.json`; stap 08 neemt dat bestand mee in de losse HTML.

## Bronnen (gecontroleerd 18 december 2026)

| Bron | Inhoud | Actualiteit | Licentie |
| --- | --- | --- | --- |
| PDOK, *Waterschappen Waterbeheergebieden IMWA*, collectie `peilbesluitgebied` | ca. 1.400 peilbesluitgebieden van Vallei en Veluwe in het kaartvlak, meestal genoemd naar de stuw (`GPG_...`). Geen peilwaarden. De collectie `peilgebied` bevat voor dit waterschap niets, alleen gebieden van De Stichtse Rijnlanden, Zuiderzeeland en AGV aan de rand. | geregistreerd 21-10-2025 | CC BY-SA 4.0 (licentielink van de OGC API) |
| ArcGIS-laag *Peilvakken* van Waterschap Vallei en Veluwe | peilvakken (een gebied per regelend kunstwerk) met `WS_MAX_PEIL`, `WS_MIN_PEIL`, onder- en bovengrens, type peilvak | laatst bewerkt 4 april 2025; publicatiedatum in de metadata 31-03-2022; actualiteit volgens de metadata "onbekend" | geen open licentie vermeld, alleen "Waterschap Vallei en Veluwe" |

## Aannames en onzekerheden

- Het maximumpeil wordt gelezen als zomerpeil en het minimumpeil als winterpeil.
  Deltares' `nlmod` leest deze velden ook zo, maar het waterschap bevestigt het
  niet. Navragen bij het waterschap.
- Waarden 999 of -999, en waarden buiten -5 tot 60 m NAP, worden als onbekend
  behandeld.
- Een streefpeil is het peil dat het waterschap nastreeft, geen gemeten
  waterstand. De begrenzing is indicatief (metadata van het waterschap).
- Gemeten waterstanden: er zijn geen open meetreeksen van het waterschap
  gevonden. Rijkswaterstaat meet wel het peil van het Eemmeer (Waterinfo).

## Haalbaarheid: de REM bouwen op streefpeilen (nog niet gebouwd)

Op dit moment wordt het waterpeil van de REM (stap 10 en 11) benaderd uit de
laagste oever in AHN4. Met de peilvakken kan het peilvlak in plaats daarvan
per peilvak het streefpeil krijgen: dat geeft trappen bij de stuwen en een
zomer- en een wintervariant. Dit lijkt haalbaar voor het gestuwde deel van de
beken. Aandachtspunten:

- Er zijn streefpeilen per peilvak nodig, dus de ArcGIS-laag (zie de licentie hierboven).
- Peilvakken zonder peil, en het ongestuwde deel van de Eem (peil afhankelijk van het
  Eemmeer, ongeveer -0,2 tot -0,1 m NAP (te controleren), en van de afvoer), moeten worden aangevuld uit de
  oevermethode of uit metingen van Rijkswaterstaat.
- In het vrij afstromende deel van de beken ligt het water boven het
  streefpeil van de stuw, dus daar blijft de oevermethode nauwkeuriger.
