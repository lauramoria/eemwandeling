# Toxische druk van stofmengsels (stap 19)

Deze stap rekent de gemeten stofconcentraties bij de meetpunten langs de route
om naar de **toxische druk**: het geschatte deel van de soorten dat bij dat
mengsel boven zijn effectniveau wordt blootgesteld (msPAF). De kaartlaag
"Toxische druk van stoffen" staat standaard uit.

## Methode

Gevolgd is het chemiespoor van de ecologische sleutelfactor Toxiciteit
(SFTox versie 2, STOWA), zoals beschreven in het *Protocol toepassing chemie
rekentool* en de notitie *Chemische verontreiniging en ecologische toestand.
Onderbouwing van de klassen-indeling* (KIWK Toxiciteit, 2023).

1. Per stof volgt uit de gemeten concentratie en een soortgevoeligheids-
   verdeling (SSD) de potentieel aangetaste fractie soorten (PAF). De SSD is
   lognormaal, met een midden `mu` (10-log van de mediane concentratie in
   µg/l) en een helling `sigma`.
2. Twee eindpunten: de chronische NOEC-SSD (begin van hinder) en de acute
   EC50-SSD (ernstige effecten).
3. Stoffen met hetzelfde werkingsmechanisme worden bij elkaar opgeteld
   (concentratie-additie via hazard units); tussen werkingsmechanismen worden
   de fracties gecombineerd als onafhankelijke werking
   (`msPAF = 1 - Π(1 - PAF)`).
4. Per meetpunt en jaar wordt het hoogste monster van dat jaar getoond
   (vuistregel 1 van SFTox: prioriteer vanaf de hoogste toxische druk).

### Klassegrenzen

| Klasse | Grens | Betekenis |
| --- | --- | --- |
| zeer goed (blauw) | msPAF-NOEC ≤ 0,005 | verwaarloosbare toxische druk |
| goed (groen) | msPAF-NOEC ≤ 0,05 | geringe toxiciteit, 95%-beschermingsniveau |
| matige toxische druk (geel) | msPAF-EC50 ≤ 0,005 | matige belemmering |
| hoge toxische druk (oranje) | msPAF-EC50 0,005–0,1 | sterke belemmering |
| zeer hoge toxische druk (rood) | msPAF-EC50 > 0,1 | zeer sterke belemmering |

Bron van de grenzen: KIWK Toxiciteit (2023), *Chemische verontreiniging en
ecologische toestand*, paragraaf 2.4.

## Gegevens

- **Metingen**: Waterkwaliteitsportaal (Informatiehuis Water), meetgegevens
  oppervlaktewater 2019–2025, data Waterschap Vallei en Veluwe en
  Rijkswaterstaat. Dezelfde download als stap 16 (`data/raw/wkp/`).
- **SSD's**: Posthuma, L., Van Gils, J., Zijp, M.C., Van de Meent, D. & De
  Zwart, D. (2019), *Species sensitivity distributions for use in
  environmental protection, assessment, and management of aquatic ecosystems
  for 12 386 chemicals*, Environmental Toxicology and Chemistry 38(4),
  905–917, doi:10.1002/etc.4373, aanvullend bestand
  `etc4373-sup-0002-supmat.xlsx`, licentie CC BY-NC 4.0.

Het SSD-bestand staat **niet** in deze repository. Download het bij het
artikel en zet het in `data/raw/ssd/`. Zonder dat bestand stopt stap 19 met
een melding.

- **Stofgroepen**: `data/stofgroepen.csv` deelt de stoffen die in deze
  meetreeksen bijdragen in als gewasbeschermingsmiddel, geneesmiddel, PAK of
  metaal/ion. De indeling is met de hand gemaakt op basis van de stofnamen en
  is te corrigeren. Stoffen die er niet in staan tellen wel mee in de totale
  toxische druk, maar niet in een groep; het gaat om stoffen met een
  verwaarloosbare bijdrage (PAF < 0,0001 in alle monsters).

## Keuzes en beperkingen

- **Metingen onder de meetgrens tellen niet mee**, zoals de rekentool van
  SFTox het ook doet. Veel bestrijdingsmiddelen worden meestal niet
  aangetoond; de berekende druk van die groep is daarom eerder een
  onderschatting dan een overschatting. Het aantal gemeten stoffen per jaar
  staat in de popup, zodat een lage waarde te plaatsen is.
- **Geen correctie voor biobeschikbaarheid**. De rekentool van SFTox corrigeert
  met pH, DOC, hardheid en dergelijke; dat is hier niet gedaan. Dat raakt
  vooral metalen.
- **Stoffen die ook van nature voorkomen** (metalen, chloride, sulfaat,
  ammonium, nitraat, fosfaat) staan apart. In de kaart is de klasse berekend
  *zonder* die stoffen. Met die stoffen erbij valt bijna elk punt in een hoge
  klasse, vooral door ijzer, mangaan en magnesium. SFTox waarschuwt daar
  expliciet voor: bij een door grondwater gevoede beek kan dat de natuurlijke
  achtergrond zijn. Of een verhoogd gehalte door menselijk handelen komt, is
  een vraag voor het waterschap.
- **Alleen goede SSD's**: gebruikt zijn SSD's met beide parameters, meer dan
  vijf getoetste taxa en gemeten of hooguit licht geëxtrapoleerde data
  (kwaliteitscode 11xx/12xx met herkomst 1 of 2). SSD's op basis van
  read-across of weinig taxa blijven buiten de berekening. Welke stoffen de
  rekentool van STOWA zelf als kwaliteit A of B rekent, staat niet in de open
  gegevens; deze afbakening is dus een eigen benadering.
- **Herkomst per overschrijding** staat niet in de open meetgegevens. De kaart
  laat alleen zien welke stoffen bijdragen, niet of die uit landbouw,
  riooloverstort, rwzi of verkeer komen. Dat is een vraag aan het waterschap.
- De berekening is een eigen toepassing van de methode, niet een uitvoer van
  de officiële rekentool van STOWA, en is niet door het waterschap getoetst.

## Uitvoer

| Bestand | Inhoud |
| --- | --- |
| `web/wkp_mspaf.json` | kaartlaag: per meetpunt en jaar de klasse, msPAF per eindpunt en stofgroep, en de stoffen met de grootste bijdrage |
| `output/waterkwaliteit/mspaf_per_monster.csv` | per monster: msPAF, klasse, aantal gemeten stoffen en aantal onder de meetgrens |
| `output/waterkwaliteit/mspaf_stoffen.csv` | per meetpunt en stof: hoogste PAF, chronisch en acuut |
| `output/waterkwaliteit/ssd_gebruikt.csv` | per gemeten stof: stofgroep, aantal metingen (en hoeveel boven de meetgrens), de SSD-parameters mu en sigma voor beide eindpunten, de kwaliteitscode, en of de stof meetelt |

In de laatste tabel staat ook wat er *niet* meetelt. Van de 270 stoffen die in 2019-2025 bij de stops zijn aangetoond, tellen er 170 mee: 38 hebben geen SSD in Posthuma et al. (2019) en bij 62 haalt de SSD de kwaliteitstoets niet. Bij de stoffen zonder SSD zitten de PFAS; hun bijdrage aan de toxische druk is dus niet berekend. Deze tabel bevat SSD-parameters uit een CC BY-NC 4.0-bestand en staat daarom alleen in `output/` (niet in de repository en niet op de kaart).

Draaien: `Rscript scripts/19_toxische_druk_mspaf.R` (of
`Rscript scripts/run_pipeline.R 19`), daarna stap 08 voor de losse HTML-kaart.

Deze tekst en de berekening zijn met AI-ondersteuning gemaakt en vragen
controle door een deskundige voordat ze gedeeld of gepubliceerd worden.
