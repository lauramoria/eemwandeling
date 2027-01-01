// Keeps the page and the map tiles available without reception.
// Own files: network first (3 s), then the stored copy. Tiles: stored copy first.
const APP = 'onderweg-app', TILES = 'onderweg-tegels';
const FILES = ['./', 'onderweg.css', 'onderweg.js', 'leaflet.css', 'leaflet.js', 'data.json'];

self.addEventListener('install', e => e.waitUntil(
  caches.open(APP)
    .then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' }))))
    .then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));

async function own(event) {
  const cache = await caches.open(APP);
  const stored = await cache.match(event.request, { ignoreSearch: true });
  const fresh = fetch(event.request).then(async r => {
    if (r.ok) await cache.put(event.request.url.split(/[?#]/)[0], r.clone());
    return r;
  });
  if (!stored) return fresh;
  event.waitUntil(fresh.catch(() => {}));
  const slow = new Promise(ok => setTimeout(ok, 3000, stored.clone()));
  return Promise.race([fresh.then(r => (r.ok ? r : stored)).catch(() => stored), slow]);
}

async function tile(request) {
  const cache = await caches.open(TILES);
  const stored = await cache.match(request.url);
  if (stored) return stored;
  const r = await fetch(request);
  if (r.ok && r.type !== 'opaque') cache.put(request.url, r.clone()).catch(() => {});
  return r;
}

self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  const url = new URL(e.request.url);
  if (url.hostname === 'service.pdok.nl') e.respondWith(tile(e.request));
  else if (url.href.startsWith(self.registration.scope)) e.respondWith(own(e));
});
