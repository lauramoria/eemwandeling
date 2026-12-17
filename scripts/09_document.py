"""Step 09: route document (Markdown and Word) from the same tables as the map.

Inputs : data/route_beschrijving.csv, data/stopplaatsen.csv, data/water_en_mensen.csv,
         output/Eemwandeling_route_vergelijking.csv, output/Eemwandeling_controlepunten.csv,
         output/Eemwandeling_lengteprofielen.csv, work/routes.gpkg
Outputs: output/Eemwandeling_routeopties.md and .docx (needs pandoc: https://pandoc.org)
"""
import datetime
import shutil
import subprocess
import pandas as pd
import geopandas as gpd
from config import DATA, OUT, WORK, ROUTES, PROFIELEN

nl = lambda v: f"{v:.1f}".replace(".", ",")


def main():
    B = pd.read_csv(DATA / "route_beschrijving.csv").set_index("route")
    V = pd.read_csv(OUT / "Eemwandeling_route_vergelijking.csv")
    C = pd.read_csv(OUT / "Eemwandeling_controlepunten.csv")
    P = pd.read_csv(OUT / "Eemwandeling_lengteprofielen.csv")
    S = gpd.read_file(WORK / "routes.gpkg", layer="stopplaatsen_per_route")
    R = gpd.read_file(WORK / "routes.gpkg", layer="routes").set_index("route")
    W = pd.read_csv(DATA / "water_en_mensen.csv")
    md = [f"# Eemwandeling: drie routeopties van beek naar Eemmeer\n",
          f"*Werkversie {datetime.date.today():%d-%m-%Y}. Routes berekend, nog niet verkend; laten controleren voor gebruik buiten het kernteam.*\n",
          "Per route zijn twee varianten berekend: **dicht bij het water** en **zo veel mogelijk onverhard** "
          "(mijdt verharde wegen en fietspaden waar dat kan). Beide lopen langs dezelfde stopplaatsen.\n",
          "**Eerste idee.** Alle routes en stops zijn een voorstel, nog zonder verhalen van bewoners, wijkkranten, de historische kring en mensen van het waterschap. Ik heb geen enkele stop bezocht. Of je er echt bij het water kunt komen, moet in het veld blijken. Elke stop is optioneel.\n"]
    for prof, pinfo in PROFIELEN.items():
        Vp = V[V.profiel == prof]
        up = Vp[Vp.deel != "Eem"].set_index("route")
        eem = Vp[Vp.deel == "Eem"].iloc[0]
        Rp = R[R.profiel == prof]
        md += [f"## In het kort: {pinfo['naam']}\n",
               "| | " + " | ".join(B.loc[r, "naam"] for r in ROUTES) + " |",
               "|---|" + "---|" * len(ROUTES)]
        rows = [("Tot Amersfoort (km)", lambda r: nl(up.loc[r, "km"])),
                ("Totaal tot het Eemmeer (km)", lambda r: nl(Rp.loc[r, "km"])),
                ("waarvan voetpad (km)", lambda r: nl(up.loc[r, "km_voetpad"] + eem.km_voetpad)),
                ("waarvan fietspad (km)", lambda r: nl(up.loc[r, "km_fietspad"] + eem.km_fietspad)),
                ("waarvan onverhard pad (km)", lambda r: nl(up.loc[r, "km_onverhard"] + eem.km_onverhard)),
                ("waarvan verharde weg (km)", lambda r: nl(up.loc[r, "km_weg"] + eem.km_weg)),
                ("waarvan over Klompenpad of streekpad (km)", lambda r: nl(up.loc[r, "km_wandelroute"] + eem.km_wandelroute)),
                ("Maaiveld bij de start (m NAP)", lambda r: nl(P[(P.route == r) & (P.profiel == prof)].maaiveld_m_nap.iloc[:10].mean())),
                ("Tot Amersfoort binnen 150 m van het water", lambda r: f"{up.loc[r, 'pct_binnen_150m_water']}%")]
        md += [f"| {lab} | " + " | ".join(f(r) for r in ROUTES) + " |" for lab, f in rows]
        md += [""]
    md += ["De routes zijn berekend over het padennetwerk van OpenStreetMap, met voorkeur voor paden dicht bij het water "
           "en voor gemarkeerde wandelroutes (Klompenpaden, streekpaden). Voetpad, fietspad, onverhard en weg zijn daarna elke 10 m "
           "getoetst aan de BGT (Basisregistratie Grootschalige Topografie, de meest gedetailleerde kaart van Nederland). "
           "Paden die niet als weg- of padvlak in de BGT staan (veld- en bospaden) tellen als onverhard; die stukken vooral in het veld controleren.\n"]
    S = S[S.profiel == "water"]
    C = C[C.profiel == "water"]

    for r in list(ROUTES) + ["E"]:
        b = B.loc[r]
        md += [f"## {b.naam}\n", f"**Waarom deze route.** {b.sterk}\n", f"**Waarom niet.** {b.minder}\n",
               "**Stopplaatsen**\n"]
        ss = S[S.route == (r if r != "E" else list(ROUTES)[0])]
        ss = ss[ss.id.str.startswith(r)] if r != "E" else ss[ss.id.str.startswith("E")]
        for _, s in ss.sort_values("km_langs_route").iterrows():
            extra = f" (zijsprong ±{round(s.afstand_tot_route_m, -2):.0f} m)" if s.afstand_tot_route_m > 200 else ""
            goed = f" *Wat helpt het water hier:* {s.goed}" if isinstance(s.goed, str) and s.goed else ""
            speelt = f" *Wat speelt hier:* {s.speelt}" if isinstance(s.speelt, str) and s.speelt else ""
            md.append(f"- **{s.id} {s.naam}**{extra}. {s.verhaal}{goed}{speelt}")
        if r != "E":
            md += ["", "**Te controleren** (variant dicht bij het water; km langs de route)\n"]
            cc = C[(C.route == r) & ~C.omschrijving.str.match(r"^E\d")]
            km_amf = S[(S.route == r) & (S.id == "E01")].km_langs_route.iloc[0]
            for _, c in cc[cc.km <= km_amf + 0.5].iterrows():
                md.append(f"- km {nl(c.km)}: {c.omschrijving}")
        else:
            md += ["", "**Te controleren langs de Eem** (km vanaf de Koppelpoort)\n"]
            r0 = list(ROUTES)[0]
            km_amf = S[(S.route == r0) & (S.id == "E01")].km_langs_route.iloc[0]
            for _, c in C[(C.route == r0) & (C.km > km_amf + 0.5)].iterrows():
                md.append(f"- km {nl(c.km - km_amf)}: {c.omschrijving}")
            md += ["", "**Water en mensen langs de Eem**\n"]
            md += [f"- **{w.naam}** ({w.adres}). {w.toelichting}" for _, w in W.iterrows()]
        md.append("")

    md += ["## Hoe gemaakt\n",
           "Alles is opnieuw te maken met de scripts in de map Eemwandeling_kaart (Python en QGIS), zonder AI. "
           "Data: BRT TOP10NL en AHN via PDOK (Kadaster, CC BY 4.0; AHN CC0). Teksten en bronnen per stop staan in "
           "data/stopplaatsen.csv, de routebeschrijvingen in data/route_beschrijving.csv.\n"]
    out = OUT / "Eemwandeling_routeopties.md"
    out.write_text("\n".join(md), encoding="utf-8")
    print("->", out)
    if shutil.which("pandoc"):
        subprocess.run(["pandoc", str(out), "-o", str(OUT / "Eemwandeling_routeopties.docx")], check=True)
        print("->", OUT / "Eemwandeling_routeopties.docx")
    else:
        print("pandoc niet gevonden: alleen Markdown gemaakt")


if __name__ == "__main__":
    main()
