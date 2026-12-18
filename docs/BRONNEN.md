# Eemwandeling-kaart: databronnen en werkwijze

Stand: 17 december 2026. Werkversie: inhoud en routes moeten nog door mensen worden nagekeken voordat ze breder gedeeld worden.

De kaart is volledig gemaakt uit open data (PDOK en OpenStreetMap), openbare rapporten en zes handgemaakte tabellen in `data/`. Online: <https://lauramoria.github.io/eemwandeling/>.

## Gebruik van AI

De scripts in `scripts/` en `tests/`, de opbouw van de kaart en de berekeningen (routes, BGT-toets, hoogte, vergelijkingen) zijn gemaakt met hulp van AI (Claude, Anthropic). De stopteksten zijn door de auteur geschreven of overgenomen uit de genoemde bronnen.

- AI schreef code op aanwijzing. Keuzes over routes, stops, bronnen en formulering liggen bij de auteur.
- Elke stap is opnieuw uit te voeren met open data en de scripts in deze repository, zonder AI. Wat de kaart toont, volgt uit de data en de code, niet uit een AI-antwoord.
- Getallen en bronverwijzingen komen uit de genoemde bronnen en zijn daartegen te controleren.
- Controle: een automatische toets van de tabellen (`tests/check_data.R`) en menselijke controle van routes en kaart. Die menselijke controle is nog niet afgerond.

## Open databronnen

| Bron | Leverancier | Wat gebruikt | Licentie | Hoe opgehaald | Script |
| --- | --- | --- | --- | --- | --- |
| BRT TOP10NL | Kadaster via PDOK | waterlopen, wegen en paden, zuiveringsinstallaties, hoofdwegen, spoor, namen | CC BY 4.0 | OGC API Features | 01, 02 |
| AHN4 (dtm_05m, ingewonnen 2020–2022) | Rijkswaterstaat en Het Waterschapshuis via PDOK | hoogtekaart en lengteprofielen, op 25 m; hoogtekaart in AHN-kleuren op de webkaart | CC0 | WCS | 01, 04, 15 |
| BGT wegdeel | bronhouders via PDOK | toets van de route elke 10 m: soort pad en verharding | CC0 1.0 | OGC API, automatisch in stap 03c (met downloaddatum) | 03c |
| OpenStreetMap-paden | OpenStreetMap-bijdragers | padennetwerk voor de routeberekening | ODbL | Overpass API, met de hand | 02b, 03 |
| OpenStreetMap-wandelroutes | OpenStreetMap-bijdragers | Klompenpaden, streekpaden, LAW-routes | ODbL | Overpass API, met de hand | 02b, 03 |
| BRT Achtergrondkaart (standaard) | Kadaster via PDOK | achtergrond van de webkaart en in QGIS/QField | CC BY 4.0 | WMTS | 06, 08 |
| Peilbesluitgebieden (IMWA) | Waterschap Vallei en Veluwe via Het Waterschapshuis en PDOK | peilgebieden per stuw, zonder streefpeil (optionele laag) | CC BY-SA 4.0 (volgens de PDOK OGC API, 18-12-2026) | OGC API Features | 14 |
| Peilvakken | Waterschap Vallei en Veluwe (ArcGIS, beheerregister/DAMO) | peilvakken met minimum- en maximumstreefpeil, onder- en bovengrens (optionele laag; geen zomer-/winterpeil) | geen licentie vermeld | ArcGIS REST | 14 |

De licenties van TOP10NL en BGT zijn op 17 december 2026 gecontroleerd in de PDOK OGC API. Die van AHN en de Achtergrondkaart zijn nog niet opnieuw gecontroleerd.

## Bronnen voor nutriënten, waterkwaliteit en natuur

Deze en alle andere bronnen (geschiedenis, beekherstel, routes, kaartdata) staan in `data/bronnen.csv`, op de kaart als laag *Bronnen per stop* (standaard uit) en in de sectie *Bronnen* onder de kaart. De tabel beschrijft per bron ook wat er is overgenomen en hoe het is bewerkt.

- Schipper, P., H. Agricola, E. van Boekel, L. van Gerven en L. Renaud (2020). *Gebiedsanalyse nutriënten in oppervlaktewateren Gelderse Vallei en oostzijde Utrechtse Heuvelrug.* Wageningen Environmental Research, rapport 3041. <https://doi.org/10.18174/537443>. Cijfers over 2010–2017.
- Schipper, P., M. Hehenkamp, Y. Mi-Gegotek, P. Groenendijk, L. Renaud, E. van Boekel en W. Savonije (2025). *Landelijke bronnenanalyse nutriënten regionale oppervlaktewaterlichamen Kaderrichtlijn Water.* Wageningen Environmental Research, rapport 3442. <https://doi.org/10.18174/695609>. Cijfers over 2017–2022.
- Waterschap Vallei en Veluwe (2022). *Factsheets KRW oppervlaktewater, SGBP 2022–2027* (versie 12-05-2022). Waterkwaliteitsportaal, <https://www.waterkwaliteitsportaal.nl>.
- Roodhart, C., L. Dubbeldam, P. Horssen, J. van der Winden, C. Dreef en E. Hoevenaar (2024). *De Eem: Kansen voor natuur.* In opdracht van Provincie Utrecht.

De twee WEnR-rapporten verschillen in periode, gebiedsindeling en definitie van historische bemesting. Hun cijfers zijn daarom niet één op één te combineren.

## Handgemaakte tabellen

| Bestand | Inhoud |
| --- | --- |
| `stopplaatsen.csv` | 26 stops met verhaal, positie, hoe de positie bepaald is, en bron. Dit bestand bepaalt de routes. |
| `bronnen.csv` | Alle 42 bronnen van kaart en stopteksten, met de stops of kaartlagen waar ze gebruikt worden; bij de nutriënten- en natuurrapporten ook wat er gebruikt en bewerkt is. |
| `rwzi_namen.csv` | Namen van 7 rwzi's, gekoppeld op ligging binnen 1,5 km. |
| `route_beschrijving.csv` | Per route: waarom deze route en waarom niet. |
| `water_en_mensen.csv` | Roeivereniging, kano- en supverhuur, fietsboot. |
| `dagindeling.csv` | Routes van ongeveer 40 km in drie dagen, met twee stops per dag; eigen voorstel, nog niet verkend. |
| `startpunten.csv` | Startpunt van een driedaagse route waar geen stop ligt (Achterveld); ligging langs de berekende route, eigen voorstel. |
| `landschapsnamen.csv` | 7 landschapsnamen, met de hand geplaatst. |

Er staan geen persoonsgegevens of klantdata in.

## Hoe de kaart gemaakt is

1. **01**: TOP10NL en AHN downloaden van PDOK.
2. **Met de hand**: OSM-paden en OSM-wandelroutes downloaden (zie README).
3. **02 en 02b**: basislagen en het OSM-padennetwerk maken.
4. **03**: de goedkoopste route berekenen langs alle stops met `via = ja`. De kosten per stuk pad zijn lengte × padfactor × wandelroutefactor × (1 + trek × min(afstand tot water / 60 m, 12)).
5. **03c**: de route elke 10 m toetsen aan de BGT. De BGT wordt automatisch opgehaald.
6. **04**: hoogte en lengteprofielen maken.
7. **05 en 06**: GeoPackage en QGIS/QField-project maken.
8. **07**: data voor de webkaart maken.
9. **08**: één los HTML-bestand maken.
10. **09**: routedocument maken.

Volgorde bij opnieuw draaien: 03, dan 03c, 04, 05, 07 en 08. Stap 03 overschrijft namelijk de vergelijkingstabel. GitHub Actions controleert de tabellen bij elke wijziging, bouwt stap 08 en publiceert het resultaat op GitHub Pages. Daarnaast maakt `scripts/export_veld_en_word.R` uit dezelfde kaartdata een QField-bestand, GPX per route en een Word-document; die staan bij de release *veld-nieuwste*.

## Kanttekeningen

- De stops zijn niet bezocht. De routes zijn berekend en niet verkend: toegankelijkheid, afsluitingen en oversteken moeten in het veld gecontroleerd worden.
- Klompenpaden komen uit OSM. De officiële route kan afwijken of tijdelijk verlegd zijn, bijvoorbeeld in het broedseizoen.
- Stukken pad die niet in de BGT staan, staan op de kaart onder *Te controleren*. Je kunt de lijst downloaden als CSV of GPX.
- Posities met "(locatie indicatief)" of "bij benadering" zijn niet ter plekke gecontroleerd.
