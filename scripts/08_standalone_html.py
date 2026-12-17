"""Step 08: one self-contained HTML file with map, data, elevation image and Leaflet inside.

It opens by double-clicking, also without internet (fonts fall back to the system font),
and can be shared by e-mail, Teams, SharePoint/OneDrive, a USB stick or any web host.

Inputs : web/index.html, web/data.json, web/top10.json, web/relief.webp, web/lib/leaflet.{js,css},
         optional web/rem.webp + web/rem.json (step 10)
Output : output/Eemwandeling_kaart.html
"""
import base64
import json
from config import ROOT, OUT

WEB = ROOT / "web"


def main():
    html = (WEB / "index.html").read_text(encoding="utf-8")
    css = (WEB / "lib" / "leaflet.css").read_text(encoding="utf-8")
    js = (WEB / "lib" / "leaflet.js").read_text(encoding="utf-8")
    html = html.replace('<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.css">',
                        f"<style>{css}</style>")
    html = html.replace('<script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js"></script>',
                        "<script>" + js.replace("</script>", "<\\/script>") + "</script>")
    embed = {
        "data": json.loads((WEB / "data.json").read_text(encoding="utf-8")),
        "top10": json.loads((WEB / "top10.json").read_text(encoding="utf-8")),
        "relief": "data:image/webp;base64," + base64.b64encode((WEB / "relief.webp").read_bytes()).decode(),
    }

    if (WEB / "rem.json").exists() and (WEB / "rem.webp").exists():   # optional REM layer (step 10)
        rem = json.loads((WEB / "rem.json").read_text(encoding="utf-8"))
        rem["url"] = "data:image/webp;base64," + base64.b64encode((WEB / "rem.webp").read_bytes()).decode()
        embed["rem"] = rem

    for f in sorted((WEB / "lib" / "fonts").glob("*.woff2")):
        uri = "data:font/woff2;base64," + base64.b64encode(f.read_bytes()).decode()
        html = html.replace(f"url(lib/fonts/{f.name})", f"url({uri})")
    payload = json.dumps(embed, separators=(",", ":"), ensure_ascii=False).replace("</", "<\\/")
    html = html.replace("<body>", f"<body>\n<script>window.EMBED={payload};</script>", 1)
    out = OUT / "Eemwandeling_kaart.html"
    out.write_text(html, encoding="utf-8")
    print("->", out, f"({out.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
