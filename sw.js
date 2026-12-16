// EG Tiempo Real — service worker v2: funcionamiento sin conexión y avisos push
const V = 'egtr-v4-4';
const TILES = 'egtr-tiles-2';   // la caché anterior podía contener teselas bloqueadas: se descarta
const SHELL = ['./', 'index.html', 'config.js', 'i18n.js', 'nativo.js', 'lib/supabase.js', 'lib/leaflet.js', 'lib/leaflet.css', 'manifest.webmanifest', 'datos.html', 'privacidad.html', 'acerca.html',
  'icon.svg', 'icon-192.png', 'icon-512.png', 'sc-apagon.png', 'sc-gas_si.png', 'sc-policia.png', 'sc-robo.png'];
const TILE = /\/\d+\/\d+\/\d+(@2x)?\.(png|jpg|jpeg|webp|pbf)(\?|$)/;

self.addEventListener('install', e => {
  e.waitUntil(caches.open(V).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== V && k !== TILES).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.hostname.endsWith('supabase.co')) return;   // datos siempre en vivo
  if (u.hostname.endsWith('openstreetmap.org')) return;                            // OSM: el navegador directo, sin caché propia
  if (TILE.test(u.pathname) || u.hostname.endsWith('arcgisonline.com')) {                                                      // teselas: caché primero
    e.respondWith(caches.open(TILES).then(async c => {
      const hit = await c.match(e.request);
      if (hit) return hit;
      const r = await fetch(e.request);
      if (r.ok) c.put(e.request, r.clone());                                         // nunca guardar errores (403)
      return r;
    }));
    return;
  }
  e.respondWith(fetch(e.request).then(r => {                                       // resto: red primero
    if (r.ok) { const cp = r.clone(); caches.open(V).then(c => c.put(e.request, cp)); }
    return r;
  }).catch(() => caches.match(e.request, { ignoreSearch: true })));
});

// Avisos en segundo plano
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { body: e.data && e.data.text() }; }
  e.waitUntil(self.registration.showNotification(d.title || 'EG Tiempo Real', {
    body: d.body || '', icon: 'icon-192.png', badge: 'icon-192.png', tag: d.tag, vibrate: [60, 60, 60],
    data: { url: d.url || './' }
  }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window' }).then(ws => {
    const w = ws.find(x => 'focus' in x);
    return w ? w.focus() : self.clients.openWindow(e.notification.data.url || './');
  }));
});
