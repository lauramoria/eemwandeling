// Records a walk and remarks on the phone itself. Nothing is sent: the walker
// shares a file. Every point is written to IndexedDB at once, so a reload, a
// crash or an empty battery costs at most the last point.
'use strict';
const $ = id => document.getElementById(id);
const SOORTEN = ['Pad klopt niet', 'Lastig begaanbaar', 'Mooie plek', 'Stopplaats', 'Vraag'];
const KLEUR = { L: '#d62839', V: '#7b2cbf', H: '#0a9396' };
const MERK = '--- Gegevens voor de kaart, niet aanpassen ---';
const GAT_MS = 30000;     // page out of sight longer than this = interruption
const MAX_ACC = 50;       // m; less accurate positions are not recorded
const TEGEL = 'https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0/standaard/EPSG:3857/';

// ---- storage ---------------------------------------------------------------
// One append-only store. k: 's' start of a part, 'p' point, 'x' stop, 'n' remark.
let db = null, items = [], wachtrij = [], bezig = false;

function open() {
  return new Promise((ok, fout) => {
    const r = indexedDB.open('eemwandeling-onderweg', 1);
    r.onupgradeneeded = () => r.result.createObjectStore('items', { keyPath: 'id' });
    r.onsuccess = () => { db = r.result; db.onclose = () => { db = null; }; ok(db); };
    r.onerror = () => fout(r.error);
  });
}
async function doe(modus, werk) {
  for (let poging = 0; ; poging++) {
    try {
      if (!db) await open();
      return await new Promise((ok, fout) => {
        const tx = db.transaction('items', modus), r = werk(tx.objectStore('items'));
        tx.oncomplete = () => ok(r && r.result);
        tx.onerror = tx.onabort = () => fout(tx.error);
      });
    } catch (e) {           // iOS can drop the connection after a while in the background
      db = null;
      if (poging) throw e;
    }
  }
}
async function schrijf() {
  if (bezig) return;
  bezig = true;
  try {
    while (wachtrij.length) {
      const deel = wachtrij.slice();
      await doe('readwrite', s => { deel.forEach(i => (i.weg ? s.delete(i.id) : s.put(i))); });
      wachtrij.splice(0, deel.length);
    }
  } catch (e) {
    meld('Bewaren op deze telefoon lukt niet. Sluit de pagina niet en verstuur je wandeling nu. Staat je browser in privémodus? Open de link dan in een gewoon venster.');
  } finally { bezig = false; }
}
let laatsteId = 0;
function voegToe(item) {
  laatsteId = Math.max(Date.now(), laatsteId + 1);
  items.push({ id: laatsteId, t: Date.now(), ...item });
  wachtrij.push(items[items.length - 1]);
  return schrijf();
}
async function laad() {
  await schrijf();
  if (wachtrij.length) return;
  const grens = laatsteId, uit = (await doe('readonly', s => s.getAll())) || [];
  const bekend = new Set(uit.map(i => i.id));
  items = uit.concat(items.filter(i => i.id > grens && !bekend.has(i.id)));   // keep what came in while reading
  laatsteId = items.length ? items[items.length - 1].id : 0;
}

// ---- pure helpers ----------------------------------------------------------
function afstand(a, b) {
  const r = Math.PI / 180, x = (b.lon - a.lon) * r * Math.cos((a.lat + b.lat) / 2 * r), y = (b.lat - a.lat) * r;
  return Math.hypot(x, y) * 6371000;
}
function delen(lijst) {
  const uit = [];
  for (const i of lijst) {
    if (i.k === 's') uit.push([]);
    else if (i.k === 'p') { if (!uit.length) uit.push([]); uit[uit.length - 1].push(i); }
  }
  return uit.filter(d => d.length);
}
const meters = lijst => delen(lijst).reduce((som, d) => som + d.slice(1).reduce((s, p, i) => s + afstand(d[i], p), 0), 0);
const km = lijst => (meters(lijst) / 1000).toLocaleString('nl-NL', { minimumFractionDigits: 1, maximumFractionDigits: 1 }) + ' km';
const tijd = t => new Date(t).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit' });
const dag = t => new Date(t).toLocaleDateString('nl-NL', { day: 'numeric', month: 'long', year: 'numeric' });
const opmerkingen = lijst => lijst.filter(i => i.k === 'n');
const opmTekst = n => [n.soort, n.tekst].filter(Boolean).join(': ') || 'Opmerking';
function stempel(t) {
  const d = new Date(t), p = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}`;
}
function alsTekst(lijst) {
  const p = lijst.filter(i => i.k === 'p'), n = opmerkingen(lijst), gaten = lijst.filter(i => i.k === 's' && i.gat);
  const r = ['EEMWANDELING: vastgelegd onderweg', '', 'Datum: ' + dag(lijst[0].t)];
  if (p.length) r.push(`Gelopen: ${km(lijst)}, van ${tijd(p[0].t)} tot ${tijd(p[p.length - 1].t)}`);
  if (gaten.length) r.push('Stukken zonder opname: ' + gaten.map(g => `${g.gat} min tot ${tijd(g.t)}`).join('; '));
  r.push('', `OPMERKINGEN (${n.length})`);
  n.forEach((x, i) => {
    r.push('', `${i + 1}. ${tijd(x.t)} ${opmTekst(x)}`);
    r.push(x.lat == null ? '   Plek onbekend' : `   Plek: https://www.openstreetmap.org/?mlat=${x.lat}&mlon=${x.lon}#map=17/${x.lat}/${x.lon}`);
  });
  return r.concat('', '', MERK, JSON.stringify({ versie: 1, items: lijst }), '').join('\n');
}
const xml = s => String(s).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
function alsGpx(lijst) {
  const iso = t => new Date(t).toISOString();
  return '<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="Eemwandeling onderweg" xmlns="http://www.topografix.com/GPX/1/1">\n' +
    opmerkingen(lijst).filter(n => n.lat != null).map(n => `<wpt lat="${n.lat}" lon="${n.lon}"><time>${iso(n.t)}</time><name>${xml(n.soort || 'Opmerking')}</name><desc>${xml(n.tekst || '')}</desc></wpt>\n`).join('') +
    '<trk><name>Gelopen route</name>\n' +
    delen(lijst).map(d => '<trkseg>\n' + d.map(p => `<trkpt lat="${p.lat}" lon="${p.lon}"><time>${iso(p.t)}</time></trkpt>\n`).join('') + '</trkseg>\n').join('') +
    '</trk>\n</gpx>\n';
}
// Files come from other people: keep only known fields of the expected type.
function leesBestand(tekst) {
  const plek = (lat, lon) => Number.isFinite(lat) && Number.isFinite(lon) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180;
  const i = tekst.indexOf(MERK);
  if (i >= 0) {
    const d = JSON.parse(tekst.slice(i + MERK.length));
    return d.items.filter(x => x && 'spxn'.includes(x.k) && Number.isFinite(x.t) && (x.k === 'p' ? plek(x.lat, x.lon) : true)).map(x => {
      const u = { k: x.k, t: x.t };
      if (x.k === 'p' || (x.k === 'n' && plek(x.lat, x.lon))) Object.assign(u, { lat: x.lat, lon: x.lon });
      if (x.k === 'n') Object.assign(u, { soort: String(x.soort || ''), tekst: String(x.tekst || '') });
      if (x.k === 's' && Number.isFinite(x.gat)) u.gat = x.gat;
      return u;
    });
  }
  const doc = new DOMParser().parseFromString(tekst, 'application/xml'), uit = [];
  if (doc.querySelector('parsererror') || doc.documentElement.localName !== 'gpx') throw new Error('onbekend');
  const een = (el, naam) => { const x = el.getElementsByTagNameNS('*', naam)[0]; return x ? x.textContent.trim() : ''; };
  const lees = (el, k) => {
    const lat = parseFloat(el.getAttribute('lat')), lon = parseFloat(el.getAttribute('lon'));
    if (plek(lat, lon)) uit.push({ k, t: Date.parse(een(el, 'time')) || 0, lat, lon, ...(k === 'n' ? { soort: een(el, 'name'), tekst: een(el, 'desc') } : {}) });
  };
  for (const seg of doc.getElementsByTagNameNS('*', 'trkseg')) {
    uit.push({ k: 's', t: 0 });
    for (const p of seg.getElementsByTagNameNS('*', 'trkpt')) lees(p, 'p');
  }
  for (const w of doc.getElementsByTagNameNS('*', 'wpt')) lees(w, 'n');
  return uit;
}

// ---- map -------------------------------------------------------------------
const map = L.map('map', { zoomControl: true, maxZoom: 18 }).setView([52.15, 5.49], 13);
map.attributionControl.setPrefix(false).addAttribution('BRT © Kadaster (CC BY 4.0) · paden © OpenStreetMap-bijdragers');
L.tileLayer(TEGEL + '{z}/{x}/{y}.png', { maxNativeZoom: 16, maxZoom: 18, crossOrigin: true }).addTo(map);
const ideeen = L.layerGroup().addTo(map), eigen = L.layerGroup().addTo(map), ontvangen = L.layerGroup().addTo(map);
const ikje = L.marker([0, 0], { icon: L.divIcon({ className: 'ik', iconSize: [22, 22] }), interactive: false, zIndexOffset: 1000 });
const cirkel = L.circle([0, 0], { radius: 1, color: '#1a73e8', weight: 1, fillOpacity: .12, interactive: false });
function blok(...delen) {     // popup content as text nodes, never as HTML
  const d = document.createElement('div');
  for (const [tag, tekst] of delen) { const e = document.createElement(tag); e.textContent = tekst; e.style.whiteSpace = 'pre-wrap'; d.append(e); }
  return d;
}
function tekenWandeling(laag, lijst, kleur, kies) {
  const d = delen(lijst);
  d.forEach((s, i) => {
    L.polyline(s.map(p => [p.lat, p.lon]), { color: kleur, weight: 6, opacity: .9, interactive: false }).addTo(laag);
    if (i) { const a = d[i - 1][d[i - 1].length - 1]; L.polyline([[a.lat, a.lon], [s[0].lat, s[0].lon]], { color: kleur, weight: 3, dashArray: '3 9', interactive: false }).addTo(laag); }
  });
  return opmerkingen(lijst).map((n, i) => {
    if (n.lat == null) return null;
    const m = L.marker([n.lat, n.lon], { icon: L.divIcon({ className: 'opm', html: String(i + 1), iconSize: [30, 30] }), title: 'Opmerking ' + (i + 1) }).addTo(laag);
    if (kies) m.on('click', () => kies(n)); else m.bindPopup(blok(['b', (n.t ? tijd(n.t) + ' ' : '') + n.soort], ['div', n.tekst]));
    return m;
  });
}
let lijn = null;
function teken() {
  eigen.clearLayers(); lijn = null;
  tekenWandeling(eigen, items, '#1a73e8', bewerk);
}

// ---- position and recording ------------------------------------------------
let volgt = false, wacht = null, fix = null, slot = null, hartslag = null;
const opname = () => { const l = items.filter(i => i.k === 's' || i.k === 'x').pop(); return !!l && l.k === 's'; };

function meld(tekst) { $('melding').hidden = false; $('melding').firstElementChild.textContent = tekst; }
$('melding').lastElementChild.onclick = () => { $('melding').hidden = true; };

function kijk() {
  if (wacht != null) return;
  if (!navigator.geolocation) return meld('Deze browser kan je locatie niet bepalen.');
  wacht = navigator.geolocation.watchPosition(nieuw, e => {
    if (e.code === 1) {
      navigator.geolocation.clearWatch(wacht); wacht = null; fix = null;
      meld('Geen toestemming voor je locatie. Sta locatie toe voor deze site in de instellingen van je browser of telefoon, en tik daarna op ◎.');
    }
    toon();
  }, { enableHighAccuracy: true, maximumAge: 0, timeout: 30000 });
}
function nieuw(pos) {
  const c = pos.coords;
  fix = { t: Date.now(), lat: +c.latitude.toFixed(6), lon: +c.longitude.toFixed(6), acc: Math.round(c.accuracy) };
  const ll = [fix.lat, fix.lon];
  ikje.setLatLng(ll).addTo(map); cirkel.setLatLng(ll).setRadius(fix.acc).addTo(map);
  if (volgt) map.setView(ll, Math.max(map.getZoom(), 15), { animate: false });
  if (opname() && fix.acc <= MAX_ACC) {
    controleerGat();
    const l = items.filter(i => i.k === 'p' || i.k === 's').pop();
    // standing still gives a drifting position: wait for a real step
    if (l.k === 's' || afstand(l, fix) >= Math.max(8, fix.acc / 2)) {
      voegToe({ k: 'p', lat: fix.lat, lon: fix.lon, acc: fix.acc });
      if (l.k === 's' || !lijn) { teken(); lijn = eigen.getLayers().filter(x => x instanceof L.Polyline && !x.options.dashArray).pop(); }
      else lijn.addLatLng(ll);
    }
  }
  toon();
}
// The page only gets positions while visible. A gap in the heartbeat is a gap in the walk.
function klop() { if (document.visibilityState === 'visible' && opname()) { try { localStorage.setItem('onderweg-hartslag', Date.now()); } catch (e) { /* no storage */ } } }
function controleerGat() {
  let vorige = 0;
  try { vorige = +localStorage.getItem('onderweg-hartslag') || 0; } catch (e) { /* no storage */ }
  const gat = Date.now() - vorige;
  if (opname() && vorige && gat > GAT_MS) {
    const min = Math.max(1, Math.round(gat / 60000));
    voegToe({ k: 's', gat: min });
    meld(`De opname heeft ongeveer ${min} ${min === 1 ? 'minuut' : 'minuten'} stilgestaan, omdat het scherm uit was of een andere app open was. Dat stuk staat als stippellijn op de kaart. De opname loopt nu weer.`);
  }
  klop();
}
async function houdAan() {
  if (!opname() || document.visibilityState !== 'visible' || (slot && !slot.released)) return;
  try { slot = await navigator.wakeLock.request('screen'); } catch (e) {
    slot = null;
    if (!houdAan.gemeld) { houdAan.gemeld = true; meld('Deze telefoon laat het scherm niet vanzelf aan. Zet automatisch vergrendelen uit in de instellingen (en de energiebesparing ook), anders stopt de opname.'); }
  }
}
function loop() {
  kijk(); klop(); houdAan();
  if (!hartslag) hartslag = setInterval(() => { controleerGat(); houdAan(); toon(); if (wachtrij.length) schrijf(); }, 10000);
}
function begin() {
  try { localStorage.setItem('onderweg-hartslag', Date.now()); } catch (e) { /* no storage */ }
  voegToe({ k: 's' });
  if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {});
  volg(true); loop(); toon();
}
function stop() {
  voegToe({ k: 'x' });
  clearInterval(hartslag); hartslag = null;
  $('melding').hidden = true;
  if (slot) { slot.release().catch(() => {}); slot = null; }
  toon();
}
function volg(aan) {
  volgt = aan; $('waar').setAttribute('aria-pressed', aan);
  if (aan && fix) map.setView([fix.lat, fix.lon], Math.max(map.getZoom(), 15));
}
map.on('dragstart', () => volg(false));
$('waar').onclick = () => { kijk(); volg(true); toon(); };

// ---- screens ---------------------------------------------------------------
let scherm = '';
function toon() {
  const kiest = !$('prik').hidden, rec = opname();
  const nu = document.body.classList.contains('bekijk') ? 'bekijk' : rec ? 'opname' : items.length ? 'klaar' : 'start';
  for (const s of ['start', 'opname', 'klaar', 'bekijk']) $('p-' + s).hidden = s !== nu;
  const st = $('status'), vers = fix && Date.now() - fix.t < 60000;
  st.hidden = nu === 'bekijk' || kiest || (!rec && wacht == null);
  st.classList.toggle('opname', rec);
  const gps = !vers ? 'Gps zoekt…' : fix.acc > MAX_ACC ? `Gps nog onnauwkeurig (${fix.acc} m)` : rec ? '' : `Je locatie, op ${fix.acc} m nauwkeurig`;
  st.textContent = rec ? ['Opname: ' + km(items), gps].filter(Boolean).join(' · ') : gps;
  $('donker-km').textContent = [km(items), gps].filter(Boolean).join(' · ');
  const n = opmerkingen(items).length;
  $('samenvatting').textContent = `Vastgelegd: ${km(items)} en ${n} ${n === 1 ? 'opmerking' : 'opmerkingen'}. Tik op een nummer op de kaart om een opmerking aan te passen.`;
  if (nu !== scherm) { scherm = nu; map.invalidateSize(); }
}
$('b-start').onclick = $('b-verder').onclick = begin;
$('b-stop').onclick = () => { if (confirm('Opname stoppen? Je kunt later verder opnemen.')) stop(); };
$('b-wis').onclick = async () => {
  if (!confirm('Alles wissen? Je route en opmerkingen verdwijnen van deze telefoon. Verstuur ze eerst als iemand ze nog nodig heeft.')) return;
  wachtrij = [];
  try { await doe('readwrite', s => { s.clear(); }); } catch (e) { return meld('Wissen lukt niet. Probeer het opnieuw.'); }
  items = []; concept(null); teken(); toon();
};

// dark screen: saves battery and ignores touches in a pocket
let houd = null;
$('b-donker').onclick = () => {
  $('donker').hidden = false;
  const e = document.documentElement;
  if (e.requestFullscreen) e.requestFullscreen().catch(() => {});
};
$('donker').onpointerdown = () => { clearTimeout(houd); houd = setTimeout(() => {
  $('donker').hidden = true;
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
}, 2000); };
$('donker').onpointerup = $('donker').onpointercancel = $('donker').onpointerleave = () => clearTimeout(houd);
$('donker').oncontextmenu = e => e.preventDefault();

// ---- remarks ---------------------------------------------------------------
let opm = null;      // remark in the dialog; also kept in localStorage while typing
function concept(o) { try { if (o) localStorage.setItem('onderweg-concept', JSON.stringify(o)); else localStorage.removeItem('onderweg-concept'); } catch (e) { /* no storage */ } }
SOORTEN.forEach(s => {
  const b = document.createElement('button'); b.type = 'button'; b.textContent = s;
  b.onclick = () => { opm.soort = opm.soort === s ? '' : s; vul(); concept(opm); };
  $('soorten').append(b);
});
function vul() {
  $('opm-kop').textContent = opm.id ? 'Opmerking aanpassen' : 'Opmerking';
  for (const b of $('soorten').children) b.setAttribute('aria-pressed', b.textContent === opm.soort);
  if ($('tekst').value !== opm.tekst) $('tekst').value = opm.tekst;
  $('plek').textContent = opm.lat == null ? 'Je locatie is nog niet bekend. Wijs de plek aan op de kaart.' :
    opm.bron === 'kaart' ? 'Plek: aangewezen op de kaart.' : `Plek: waar je was toen je op Opmerking tikte (op ${opm.acc} m nauwkeurig).`;
  $('b-verwijder').hidden = !opm.id;
}
function bewerk(o) { opm = { ...o }; vul(); if (!$('d-opm').open) $('d-opm').showModal(); }
function nieuweOpm() {
  const vers = fix && Date.now() - fix.t < 60000;
  bewerk({ k: 'n', t: Date.now(), soort: '', tekst: '', ...(vers ? { lat: fix.lat, lon: fix.lon, acc: fix.acc, bron: 'gps' } : {}) });
}
document.querySelectorAll('[data-doe=opmerking]').forEach(b => { b.onclick = nieuweOpm; });
$('tekst').oninput = () => { opm.tekst = $('tekst').value; concept(opm); };
function sluit() { opm = null; concept(null); $('d-opm').close(); teken(); toon(); }
$('b-annuleer').onclick = sluit;
$('d-opm').oncancel = e => { e.preventDefault(); if (!opm.tekst || confirm('Opmerking niet bewaren?')) sluit(); };
$('b-opslaan').onclick = () => {
  opm.tekst = opm.tekst.trim();
  if (!opm.tekst && !opm.soort) return $('tekst').focus();
  if (opm.id) { const i = items.findIndex(x => x.id === opm.id); items[i] = opm; wachtrij.push(opm); schrijf(); }
  else voegToe(opm);
  sluit();
};
$('b-verwijder').onclick = () => {
  if (!confirm('Deze opmerking verwijderen?')) return;
  items = items.filter(x => x.id !== opm.id); wachtrij.push({ id: opm.id, weg: true }); schrijf(); sluit();
};
$('b-plek').onclick = () => {
  $('d-opm').close(); volg(false); $('prik').hidden = false; toon();
  if (opm.lat != null) map.setView([opm.lat, opm.lon], Math.max(map.getZoom(), 16), { animate: false });
  const r = $('map').getBoundingClientRect(), k = $('prik').firstElementChild;
  k.style.left = r.left + r.width / 2 + 'px'; k.style.top = r.top + r.height / 2 + 'px';
};
$('b-hier').onclick = () => {
  const c = map.getCenter();
  Object.assign(opm, { lat: +c.lat.toFixed(6), lon: +c.lng.toFixed(6), bron: 'kaart' }); delete opm.acc;
  $('prik').hidden = true; concept(opm); toon(); bewerk(opm);
};

// ---- sharing ---------------------------------------------------------------
function download(naam, tekst, type) {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([tekst], { type })); a.download = naam;
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000);
}
const naam = () => 'eemwandeling_' + stempel(items[0].t) + '.txt';
function bewaar() { download(naam(), alsTekst(items), 'text/plain'); }
$('b-bewaar').onclick = () => { bewaar(); meld('Het bestand staat bij je downloads. Je kunt het als bijlage meesturen in een e-mail of WhatsApp-bericht.'); };
$('b-deel').onclick = async () => {
  // .txt, because Chrome does not share .gpx or .json files
  const files = [new File([alsTekst(items)], naam(), { type: 'text/plain' })];
  if (navigator.canShare && navigator.canShare({ files })) {
    try {
      await navigator.share({ files });
      return meld('Kijk even of het bericht echt verstuurd is. Je wandeling blijft op deze telefoon staan tot je hem wist.');
    } catch (e) { if (e.name === 'AbortError') return; }
  }
  bewaar();
  meld('Delen lukt niet rechtstreeks. Het bestand staat nu bij je downloads: stuur het als bijlage mee in een e-mail of WhatsApp-bericht.');
};

// ---- received files --------------------------------------------------------
function bekijk(aan) {
  document.body.classList.toggle('bekijk', aan);
  history.replaceState(null, '', aan ? '#bekijk' : location.pathname);
  if (aan) map.removeLayer(eigen); else { map.addLayer(eigen); ontvangen.clearLayers(); $('lijst').replaceChildren(); }
  toon();
}
$('b-bekijk').onclick = () => bekijk(true);
$('b-terug').onclick = () => bekijk(false);
$('bestanden').onchange = async e => {
  const kleuren = ['#1a73e8', '#c2410c', '#15803d', '#a21caf', '#0e7490', '#4d3b00'], mis = [];
  for (const f of [...e.target.files]) {
    let l;
    try { l = leesBestand(await f.text()); if (!l.length) throw new Error('leeg'); } catch (fout) { mis.push(f.name); continue; }
    const el = document.createElement('article'), c = kleuren[$('lijst').children.length % kleuren.length], laag = L.featureGroup().addTo(ontvangen);
    const marks = tekenWandeling(laag, l, c), n = opmerkingen(l), p = l.filter(i => i.k === 'p' && i.t);
    el.style.setProperty('--c', c);
    el.append(...blok(['h2', f.name], ['div', (p.length ? dag(p[0].t) + ', ' : '') + km(l) + ', ' + n.length + (n.length === 1 ? ' opmerking' : ' opmerkingen')]).childNodes);
    const ol = document.createElement('ol');
    n.forEach((x, i) => {
      const li = document.createElement('li'), b = document.createElement('button'); b.type = 'button';
      b.textContent = (x.t ? tijd(x.t) + ' ' : '') + opmTekst(x) + (marks[i] ? '' : ' (plek onbekend)');
      b.onclick = () => { if (marks[i]) { map.setView(marks[i].getLatLng(), 16); marks[i].openPopup(); } };
      li.append(b); ol.append(li);
    });
    const g = document.createElement('button'); g.type = 'button'; g.textContent = 'Bewaar als GPX (voor QGIS)';
    g.onclick = () => download(f.name.replace(/\.[^.]*$/, '') + '.gpx', alsGpx(l), 'application/gpx+xml');
    el.append(ol, g); $('lijst').append(el);
    if (laag.getLayers().length) map.fitBounds(laag.getBounds(), { padding: [30, 30], maxZoom: 16 });
  }
  e.target.value = '';
  if (mis.length) meld('Niet te lezen: ' + mis.join(', ') + '. Kies een .txt van deze pagina of een .gpx.');
};

// ---- start -----------------------------------------------------------------
async function tegelsOpslaan(tegels) {
  if (!('caches' in window)) return;
  const c = await caches.open('onderweg-tegels'), over = tegels.map(t => TEGEL + t + '.png'), totaal = over.length;
  let goed = 0;
  const werker = async () => {
    for (let u; (u = over.shift());) {
      try { if (!(await c.match(u))) { const r = await fetch(u); if (!r.ok) continue; await c.put(u, r); } goed++; } catch (e) { /* no reception: next visit */ }
      $('offline').textContent = `Kaart opslaan voor onderweg: ${Math.round(100 * goed / totaal)}%.`;
    }
  };
  await Promise.all([werker(), werker(), werker(), werker()]);
  $('offline').textContent = goed === totaal ? 'De kaart van de Barneveldse Beek is opgeslagen en werkt ook zonder bereik.' : 'De kaart is nog niet helemaal opgeslagen. Open de pagina nog eens met goed bereik.';
}
document.addEventListener('visibilitychange', async () => {
  if (document.visibilityState !== 'visible') return;
  try { await laad(); } catch (e) { /* keep what is in memory */ }
  if (!opm) teken();
  if (opname()) { controleerGat(); loop(); }
  toon();
});
(async () => {
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
  try { await laad(); } catch (e) { meld('Deze browser kan niets bewaren. Staat hij in privémodus? Open de link dan in een gewoon venster.'); }
  teken();
  if (location.hash === '#bekijk') bekijk(true);
  else if (opname()) { controleerGat(); volg(true); loop(); }
  toon();
  try { const c = JSON.parse(localStorage.getItem('onderweg-concept')); if (c && c.k === 'n') bewerk(c); } catch (e) { /* none */ }
  try {
    const d = await (await fetch('data.json')).json();
    for (const r of d.routes) L.polyline(r.punten, { color: KLEUR[r.route], weight: 4, opacity: .55, dashArray: '8 6' }).bindPopup(blok(['b', r.naam], ['div', 'Idee voor een route: berekend, niet verkend.'])).addTo(ideeen);
    for (const s of d.stops) {
      const i = L.divIcon({ className: 'stop', html: s.id.replace(/\D0?/, ''), iconSize: [28, 28] });
      const m = L.marker([s.lat, s.lon], { icon: i, title: s.naam }).bindPopup(blok(['b', s.naam], ['div', s.verhaal])).addTo(ideeen);
      m.getElement().style.setProperty('--c', KLEUR[s.id[0]] || '#14507f');
    }
    await tegelsOpslaan(d.tegels);
  } catch (e) { /* the map and the recording work without the route ideas */ }
})();
