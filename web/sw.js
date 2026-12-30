// Rent Guru service worker — honest caching, no stale-app trap.
//
// Strategy:
// - App code & navigation (index.html, main.dart.js, flutter_bootstrap.js,
//   version.json): NETWORK-FIRST. Online users always get the newest
//   deploy; the cached copy is only an offline fallback.
// - Static assets (CanvasKit, fonts, icons, bundled assets):
//   stale-while-revalidate — fast repeat loads, refreshed in background.
// - Everything else (Supabase API/auth/realtime, any cross-origin, any
//   non-GET): never touched, never cached. Account data is NOT stored
//   offline; signed-in screens need a connection, and the UI says so.
//
// Bump CACHE_VERSION when this file's precache list changes. Old caches
// are deleted on activate.
const CACHE_VERSION = 'rent-guru-v1';
const SHELL = [
  './',
  './index.html',
  './manifest.json',
  './favicon.png',
  './icons/Icon-192.png',
  './icons/Icon-512.png',
  './icons/Icon-maskable-192.png',
  './icons/Icon-maskable-512.png',
  './icons/apple-touch-icon.png',
];

const NETWORK_FIRST = [
  /\/$/,
  /index\.html$/,
  /main\.dart\.js$/,
  /flutter_bootstrap\.js$/,
  /flutter\.js$/,
  /version\.json$/,
  /manifest\.json$/,
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(CACHE_VERSION)
      .then((cache) => cache.addAll(SHELL))
      .then(() => self.skipWaiting())
      .catch(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys.filter((k) => k !== CACHE_VERSION).map((k) => caches.delete(k))
        )
      )
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  // Same-origin only: API/auth/realtime traffic is never cached.
  if (url.origin !== self.location.origin) return;

  const networkFirst =
    request.mode === 'navigate' ||
    NETWORK_FIRST.some((pattern) => pattern.test(url.pathname));

  if (networkFirst) {
    event.respondWith(
      fetch(request)
        .then((response) => {
          if (response.ok) {
            const copy = response.clone();
            caches.open(CACHE_VERSION).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(async () => {
          const cached = await caches.match(request, { ignoreSearch: true });
          if (cached) return cached;
          if (request.mode === 'navigate') {
            const shell = await caches.match('./index.html');
            if (shell) return shell;
          }
          return new Response('Offline', { status: 503 });
        })
    );
    return;
  }

  // Stale-while-revalidate for static assets.
  event.respondWith(
    caches.match(request).then((cached) => {
      const network = fetch(request)
        .then((response) => {
          if (response.ok && response.type === 'basic') {
            const copy = response.clone();
            caches.open(CACHE_VERSION).then((cache) => cache.put(request, copy));
          }
          return response;
        })
        .catch(() => cached);
      return cached || network;
    })
  );
});

// Let the page ask a waiting worker to take over immediately (update banner).
self.addEventListener('message', (event) => {
  if (event.data === 'SKIP_WAITING') self.skipWaiting();
});
