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
