# Waterkwaliteit bij de stops (Waterkwaliteitsportaal)

*Werkversie december 2026. Script en tekst zijn met hulp van AI (Claude) gemaakt en door een mens te controleren voordat getallen in stopteksten of op de kaart komen.*

Stap 12 (`scripts/12_waterkwaliteit_wkp.R`, functies in `R/wkp.R`) haalt de metingen van het oppervlaktewater op uit het Waterkwaliteitsportaal (WKP), koppelt de meetpunten aan de stops in `data/stopplaatsen.csv` en zet de metingen naast de KRW-doelen.

## Bronnen

| Data | Bron | Periode / versie |
|---|---|---|
| Meetgegevens oppervlaktewater (IM Metingen, CSV) | WKP, module Download Data (`wkp.rws.nl/downloadmodule`), onderwerp *Oppervlaktewaterkwaliteitgegevens – Meetgegevens*, waterbeheerder Waterschap Vallei en Veluwe | meetjaren 2019–2025, opgehaald 17-12-2026 |
| KRW-doelen per waterlichaam | WKP, onderwerp *KRW-doelen*, rapportagejaar 2025 (set zoals vastgesteld in 2025 voor SGBP3, 2022–2027) | rapportagejaar 2025 |
| Officiële KRW-toetsing per meetpunt | WKP, onderwerp *KRW-toetsresultaten OW*, rapportagejaar 2025 | meetjaren tot en met 2023 |
| Nitraatnorm | Nitraatrichtlijn 91/676/EEG: 50 mg NO3/l = 11,3 mg N/l | – |

De waterbeheerder is eigenaar van de data; het Informatiehuis Water stelt ze als open data beschikbaar en vraagt om bronvermelding: *bron: Waterkwaliteitsportaal (Informatiehuis Water), data Waterschap Vallei en Veluwe*.

Een meetjaar staat ongeveer een jaar later in het WKP. Meetjaar 2026 was op 17-12-2026 nog leeg.

## Werkwijze

1. **Ophalen**: per meetjaar een zip uit de downloadmodule (`POST https://wkp.rws.nl/api/v1/data-downloads/download`), opgeslagen in `data/raw/wkp/` (niet in git). Een bestaande map wordt hergebruikt.
2. **Parameters**: stikstof totaal (`Ntot`, mg N/l), fosfor totaal (`Ptot`, mg P/l), nitraat (`NO3`, mg N/l), fosfaat (`PO4`, mg P/l), *E. coli* (`E_COLI`, kve per 100 ml) en imidacloprid (`imdcpd`, µg/l). Waarden onder de detectiegrens (`<`) tellen in gemiddelden mee als de helft van de grens, zoals in de KRW-toetsing. *E. coli* staat per monster twee keer in het bestand (aantal en concentratie); die wordt één keer geteld.
3. **Koppelen**: alle meetpunten met deze parameters binnen 2 km van een stop. Per stop is één *hoofdmeetpunt* gekozen: het dichtstbijzijnde punt in een beek of rivier (KRW-watertype R…) met N- of P-totaal in minstens twee jaren; anders het dichtstbijzijnde punt met zoveel jaren. Dit is een voorstel; de lijst met alle punten staat in `wkp_meetpunten_stops.csv`.
4. **Samenvatten** per meetpunt, jaar en parameter: aantal monsters, jaargemiddelde, zomergemiddelde (april–september), maximum en aantal onder de detectiegrens.
5. **Naast de norm**:
   - N- en P-totaal: zomergemiddelde naast de klassengrenzen van het KRW-waterlichaam waarin het punt ligt (goed / matig / ontoereikend / slecht). Punten buiten een KRW-waterlichaam krijgen geen klasse.
   - Imidacloprid: jaargemiddelde naast de JG-MKN van 0,0083 µg/l (maximum naast de MAC-MKN van 0,2 µg/l), zoals in de KRW-toetsing van het WKP.
   - Nitraat: maximum naast 11,3 mg N/l.
   - Fosfaat en *E. coli*: geen KRW-norm; alleen de waarden.
6. **Officiële toetsing**: de KRW-toetsresultaten van het WKP voor de KRW-meetpunten bij de stops, ter vergelijking (die combineren soms meerdere meetpunten in een waterlichaam).

Deze samenvatting is geen officiële KRW-beoordeling: een zomergemiddelde van één punt en één jaar, vaak met 3 tot 6 monsters, is indicatief. Voor uitspraken over een waterlichaam geldt de toetsing van de waterbeheerder.

## Uitvoer (`output/waterkwaliteit/`, niet in git)

| Bestand | Inhoud |
|---|---|
| `wkp_meetpunten_stops.csv` | meetpunten binnen 2 km per stop, afstand, watertype, waterlichaam, jaren en parameters, en het voorgestelde hoofdmeetpunt |
| `wkp_metingen.csv` | de losse metingen van die punten |
| `wkp_samenvatting.csv` | per punt, jaar en parameter: n, gemiddelden, maximum, norm, klasse en bron van de norm |
| `wkp_krw_toetsing.csv` | officiële KRW-toetsing (WKP) van de KRW-meetpunten bij de stops, 2019–2023 |

## Open punten

- Stops L01 (start Lunteren) en V01 (start Wekerom) hebben geen meetpunt met deze parameters binnen 2 km.
- Bij E03 (Grote Melm) is het hoofdmeetpunt de Praamgracht in Baarn, niet de Eem; in de Eem bij Grote Melm zijn in 2019–2025 geen N/P-metingen gevonden.
- Het Eemmeer zelf valt onder Rijkswaterstaat en zit niet in deze download.
- Moorsterbeek (NL43_289853), 28-09-2021: N-totaal 69,8 mg/l, tegen 1,3–4,4 mg/l in de andere maanden. Dit trekt het zomergemiddelde van 2021 op naar 13,5 mg/l. Vraag aan het waterschap of deze waarde klopt.

## Tijdreeksen per meetpunt op de webkaart (stap 16)

Stap 16 (`scripts/16_waterkwaliteit_tijdreeksen.R`, functies in `R/wkp_series.R`) maakt de optionele kaartlaag *Waterkwaliteit – Metingen door de jaren* (standaard uit). Per meetpunt staat in de popup een klein grafiekje per parameter, met één gemeenschappelijke tijdas (2019–2025), het aantal metingen en de laatste meting.

| Reeks | Aquo-code (grootheid / parameter / hoedanigheid) | Eenheid op de kaart |
|---|---|---|
| doorzicht | ZICHT | cm (RWS levert dm; omgerekend) |
| waterdiepte | DIEPTE | cm (bron: dm). In de bron staat alleen "Diepte"; vermoedelijk de waterdiepte bij de monstername, niet bevestigd |
| fosfor totaal en orthofosfaat (één grafiek) | CONCTTE / Ptot / P en PO4 / P of Pnf | mg P/l |
| stikstof totaal, nitraat en ammonium (één grafiek, de vormen van N) | CONCTTE / Ntot / N, NO3 / N of Nnf, NH4 / N of Nnf | mg N/l |
| zuurstof en zuurstofverzadiging | CONCTTE / O2, VERZDGGD / O2 | mg/l en % |
| temperatuur, pH | T, pH | °C, – |
| zwevende stof | CONCTTE / OS | mg/l |
| N/P-verhouding | Ntot / Ptot per monster | gewicht/gewicht; monsters met een waarde onder de meetgrens tellen niet mee |
| ijzer, calcium | CONCTTE / Fe, Ca / NVT of nf | mg/l |
| sulfaat, chloride | CONCTTE / SO4, Cl / NVT (of nf) | mg/l |
| geleidbaarheid (EGV) | GELDHD / NVT, 20oC, 25oC of INSU | mS/m |
| chlorofyl-a | CONCTTE / CHLFa / NVT | µg/l |
| kroosbedekking | BEDKG / KROOS | % van het wateroppervlak |

- **Bron en periode**: WKP-meetgegevens oppervlaktewater 2019–2025 van Waterschap Vallei en Veluwe en Rijkswaterstaat (het Eemmeer, meetpunt NL80_EEMMDK23), opgehaald 19-12-2026. Meetjaar 2026 staat nog niet in het WKP.
- **Meetpunten**: punten van het waterschap binnen 2 km van een stop (zoals stap 12) en van Rijkswaterstaat binnen 3 km, met minstens 4 meetdatums. De dubbele "…KRW"-punten (zelfde plek, voor de KRW-toetsing) zijn weggelaten. Resultaat december 2026: 88 punten.
- **Eén vorm per reeks**: komt een stof in meer vormen voor (bijv. opgelost en totaal ijzer, EGV in het veld of bij 20/25 °C), dan blijft per punt de vorm met de meeste metingen; de vorm staat bij de grafiek.
- **Onder de meetgrens**: getekend op de gerapporteerde meetgrens, als open rondje.
- **Wat ontbreekt** staat per punt onder de grafiekjes ("Niet gemeten op dit punt"), in plaats van het weg te laten. Overzicht per punt: `output/waterkwaliteit/wkp_reeksen_beschikbaar.csv`.
- **Beschikbaarheid (december 2026, 88 punten)**: P, N, N/P en ammonium op alle punten; doorzicht, chloride, sulfaat en EGV op 88; waterdiepte op 87; ijzer en calcium op 55; kroosbedekking op 38 (1 tot 6 opnames, bij de plantenopname in de zomer); chlorofyl-a op 26, waarvan 22 met 6 metingen; het Eemmeer heeft er 13. In de Eem zelf meet het waterschap geen chlorofyl-a; wel in onder meer de Haarsewetering bij Eembrugge.
- Geen normen of klassen in deze laag: het zijn momentopnamen, geen KRW-oordeel. Zie de KRW-toetsing hierboven.
