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

Stap 16 (`scripts/16_waterkwaliteit_tijdreeksen.R`, functies in `R/wkp_series.R`) maakt de optionele kaartlaag *Waterkwaliteit – Metingen door de jaren* (standaard uit). Per meetpunt staat in de popup een klein grafiekje per parameter, het aantal metingen en de laatste meting.

Weergave sinds december 2026:

- **Doorzicht en waterdiepte** staan samen in één figuur als doos per jaar (kwartielen, mediaan en de laagste tot de hoogste meting), met streeplijnen bij de mediane waterdiepte en de P70-waterdiepte van dat punt. Dit volgt de opzet van de eigen extinctie- en doorzichtfiguren, waarin de normlijnen uit de waterdiepte van het gebied komen. Slibdikte staat niet in de open WKP-gegevens en ontbreekt daarom; de kaart noemt dat het onderweg zelf te meten is.
- **Tijdas per meetpunt**: alleen de perioden waarin gemeten is. Een gat van meer dan drie maanden wordt ingekort en met een onderbreking (//) gemarkeerd; de lijn is daar ook onderbroken. Jaarlabels staan alleen bij jaren met metingen. Daardoor is de as niet meer gelijk tussen punten.
- **Assen die niet op nul beginnen**: pH en temperatuur krijgen een as rond de gemeten reeks, zodat de variatie zichtbaar is.
- **N/P-verhouding**: totaal-N gedeeld door totaal-P, beide in mg/l, dus op gewichtsbasis (`wkp_np_ratio()`). Achter de grafiek staan de grenzen van Guildford & Hecky (2000), *Limnology and Oceanography* 45(6), 1213-1223, doi [10.4319/lo.2000.45.6.1213](https://doi.org/10.4319/lo.2000.45.6.1213): TN:TP op molbasis < 20 stikstofbeperkt, 20-50 beide, > 50 fosforbeperkt. Omgerekend naar gewicht met 14,007/30,974 = 0,452 geeft dat 9,0 en 22,6 mg N per mg P; die omrekening is van ons, het artikel noemt alleen de molverhouding. Het is een indicatie uit meren en oceanen, niet een oordeel per monster: bij hoge gehalten van beide is geen van tweeën echt beperkend.
- **Meetpuntsymbolen**: vierkant = macrofauna geteld, driehoek = planten opgenomen, ruit = alleen kroosbedekking geschat, cirkel = alleen watermonsters. Rijkswaterstaat-punten zijn groter. De legenda van deze symbolen staat zichtbaar onder het vinkje in het kaartmenu (en niet alleen in het i-venster); de kleurenlegenda van de toxische druk staat onder het bijbehorende vinkje.
- **Niet-plausibele waarden** blijven buiten de reeksen (`wkp_series_max` en `wkp_series_min` in `R/wkp_series.R`): ammonium boven 50 mg N/l (2 metingen), zuurstof boven 25 mg/l, zuurstofverzadiging boven 250% en pH buiten 3–11. Van **sulfaat** blijft het bovenste percentiel van alle metingen samen weg (`wkp_series_cut_top`): bij de run van december 2026 lag die grens op 192 mg/l en vielen 27 van de 2.667 metingen af. De grens wordt per run opnieuw berekend en in de log gemeld.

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

## Waterplanten per meetpunt (stap 17)

Stap 17 (`scripts/17_waterplanten_wkp.R`, functies in `R/wkp_flora.R`) voegt aan de popup van de meetpunten met een vegetatieopname een staafgrafiek toe: per opnamejaar het aantal soorten per kwaliteitsklasse, apart voor emerse planten en oeverplanten, ondergedoken waterplanten en drijvende planten en kroos, met de totale bedekking van die groeivorm erachter (rechteras).

| Onderdeel | Bron | Versie |
|---|---|---|
| Vegetatieopnamen (bedekking per soort, Tansley of %) en totale bedekking per groeivorm | WKP, meetgegevens Waterschap Vallei en Veluwe | 2019–2025 (opnamen in 2019, 2020, 2022, 2023 en 2025) |
| Soortenlijst met categorie 1–5 per KRW-watertype, score per abundantieklasse, omrekening bedekking naar abundantieklasse | WKP, onderwerp *KRW-maatlatten 2018 – Overige waterflora*, deelmaatlat soortensamenstelling | versie 2026 |
| Groeivorm per soort | WKP, onderwerp *Milieu- en habitatvoorkeuren* (EBEO-dataset) | versie 2025 |

Werkwijze:

1. **Abundantieklasse** per soort en opname uit de bedekking (% : <5 / 5–50 / ≥50; Tansley: 1–3 / 4–7 / 8–9, volgens de conversietabel van de maatlat). Komt een soort in meer zones voor (oever, emerse zone, submerse zone), dan telt de hoogste klasse.
2. **Watertype**: het KRW-watertype van het meetpunt in het WKP (in december 2026: M1a, M3, R4a, R5, R6, R7). R-typen hebben één soortenlijst; voor M-typen telt voor emerse planten de helofytenlijst en voor de andere de hydrofytenlijst.
3. **Categorie en score**: de categorie van de soort op de lijst van het watertype; staat de soort er zelf niet op maar het geslacht wel, dan de categorie van het geslacht. De score volgt uit de categorie en de abundantieklasse (tabel *score per abundantieklasse* van de maatlatgroep).
4. **Klasse**: score 2 of hoger *gewenst*, 0 of 1 *minder gewenst*, negatief *ongewenst* (vaak woekerende soorten bij hoge bedekking), geen score *niet op de soortenlijst*. Deze grenzen zijn een keuze voor de kaart, geen onderdeel van de maatlat.
5. **Groeivorm** uit de EBEO-dataset: de groeivorm met het grootste aandeel; emers en oever samen, drijfblad, kroos en flab samen. Soorten zonder groeivorm in de EBEO-dataset (vooral grassen, bramen en andere landplanten) worden niet getoond; ze staan wel in `output/waterkwaliteit/wkp_waterplanten_soorten.csv`.
6. **Bedekking** per groeivorm: emers = EMSPTN, ondergedoken = som submerse planten en draadalgen (sSUBMSPTDAGN), drijvend = drijfbladplanten + kroos + flab (opgeteld, maximaal 100 %); per parameter de hoogste waarde over de zones.

Kanttekeningen: dit is geen EKR-berekening, alleen een indeling van de gevonden soorten. Per punt zijn er 1 tot 3 opnamejaren. Veel oeversoorten staan niet op de lijsten voor beken (R-typen) en vallen daardoor in *niet op de soortenlijst*.

## Macrofauna per meetpunt (stap 18)

Stap 18 (`scripts/18_macrofauna_wkp.R`, functies in `R/wkp_macrofauna.R`) voegt aan de popup van de meetpunten met een macrofaunamonster (38 van de 88, 2019–2025, meestal één of twee jaren) per monsterjaar een balk per kenmerk toe: welk deel van de gevonden taxa bij welke voorkeur hoort.

Onder elke legenda staat een uitklapje *Wat betekenen deze woorden?* met de EBEO-termen in gewone taal (bijvoorbeeld limnofiel = houdt van stilstaand water, polysaproob = zwaar belast en zuurstofarm). Dezelfde tekst staat als tooltip op de legenda-items.

- **Bron**: macrofaunatellingen van Waterschap Vallei en Veluwe (WKP, meetgegevens); voorkeuren per taxon uit de EBEO-dataset in het WKP (*Milieu- en habitatvoorkeuren*, versie 2025).
- **Kenmerken**: stroming (rheobiont, rheofiel, indifferent, limnofiel), saprobie (oligo-, β-meso-, α-meso-, polysaproob: van weinig naar veel afbreekbaar organisch materiaal en zuurstofverbruik), trofie (oligotroof tot eutroof), zuurgraad (zuur tot basisch) en substraat (stenen tot waterplanten).
- **Macrofaunamonster**: een monster met minstens één taxon dat in de EBEO-dataset als macrofauna staat; taxa die EBEO als vis, diatomee, sieralg of plant kent, tellen niet mee.
- **Berekening**: elk taxon telt één keer per jaar (aanwezigheid, niet de aantallen). Bij een spreiding over klassen (EBEO *Verdeling (10)*: tien punten over de klassen) telt het taxon naar rato; bij meer aangekruiste substraten evenredig verdeeld. Het aandeel is genomen over de taxa met een indicatie; taxa zonder voorkeur in de EBEO-lijst (vaak families of geslachten, zoals Tubificidae of Pisidium) tellen niet mee. Per punt en jaar heeft 32–87 % (mediaan 65 %) van de taxa een indicatie; het aantal staat in de popup.
- Geen KRW-beoordeling (EKR); alleen een beschrijving van de soortensamenstelling. Een weging naar aantallen of abundantieklassen kan andere aandelen geven.
