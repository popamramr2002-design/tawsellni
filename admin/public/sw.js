/* Tawsellni admin — service worker.
 *
 * Its whole job is to make the panel installable and to keep the install from
 * dying in a tunnel: it caches the panel's own shell assets and shows a small
 * offline page when the network is gone.
 *
 * Two rules it never breaks:
 *   1. Nothing from Supabase is cached. Every admin table, RPC and session call
 *      is per-admin data; the browser must never be served a stale copy of it.
 *      Those requests are cross-origin, and the same-origin check below drops
 *      them before anything else runs.
 *   2. It only answers for URLs under its own scope, so the same worker cannot
 *      interfere with anything else the host serves.
 *
 * The scope is read from the worker's own URL instead of being hard-coded, so
 * this one file works at '/' (Freebuff Sites) and at '/tawsellni/admin/' (GitHub Pages).
 */
const VERSION = 'v1';
const SCOPE = new URL('./', self.location.href).pathname; // '/' or '/tawsellni/admin/'
const OFFLINE_URL = `${SCOPE}offline.html`;

const STATIC_CACHE = `tawsellni-static-${VERSION}`;
const PAGE_CACHE = `tawsellni-pages-${VERSION}`;

// Everything the offline page and the home-screen icon need, nothing else.
const PRECACHE = [
  OFFLINE_URL,
  `${SCOPE}manifest.webmanifest`,
  `${SCOPE}icons/icon-192.png`,
  `${SCOPE}icons/icon-512.png`,
];

// Paths (relative to the scope) that must always come from the network: auth,
// REST/RPC calls and anything else that answers with this admin's own data.
const NEVER_CACHE = ['auth/', 'rest/', 'rpc/', 'api/', 'storage/'];

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(STATIC_CACHE);
      // cache: 'reload' so a new worker never seeds itself from a stale HTTP cache.
      await cache.addAll(PRECACHE.map((url) => new Request(url, { cache: 'reload' })));
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter((key) => key.startsWith('tawsellni-') && key !== STATIC_CACHE && key !== PAGE_CACHE)
          .map((key) => caches.delete(key)),
      );
      await self.clients.claim();
    })(),
  );
});

function isCacheable(response) {
  if (!response || !response.ok) return false;
  if (response.type === 'opaque' || response.type === 'opaqueredirect') return false;
  const control = response.headers.get('cache-control') ?? '';
  return !/no-store|private/i.test(control);
}

/** Network first, cache as the fallback; pages fall back to the offline page. */
async function networkFirst(request, cacheName, fallbackUrl) {
  const cache = await caches.open(cacheName);
  try {
    const response = await fetch(request);
    if (isCacheable(response)) await cache.put(request, response.clone());
    return response;
  } catch (error) {
    const cached = await cache.match(request, { ignoreSearch: request.mode === 'navigate' });
    if (cached) return cached;
    if (fallbackUrl) {
      const offline = await caches.match(fallbackUrl);
      if (offline) return offline;
    }
    throw error;
  }
}

/** Cached immediately, refreshed in the background: hashed build assets. */
async function staleWhileRevalidate(request, cacheName) {
  const cache = await caches.open(cacheName);
  const cached = await cache.match(request);
  const network = fetch(request)
    .then(async (response) => {
      if (isCacheable(response)) await cache.put(request, response.clone());
      return response;
    })
    .catch(() => null);
  if (cached) {
    void network;
    return cached;
  }
  const response = await network;
  if (response) return response;
  throw new Error('offline');
}

self.addEventListener('fetch', (event) => {
  const request = event.request;

  // Writes, uploads and anything that is not a plain read go straight through.
  if (request.method !== 'GET') return;
  if (request.headers.has('range')) return;

  const url = new URL(request.url);
  // Cross-origin (Supabase, Google Fonts) is never touched or cached.
  if (url.origin !== self.location.origin) return;
  if (!url.pathname.startsWith(SCOPE)) return;

  const relative = url.pathname.slice(SCOPE.length);
  if (NEVER_CACHE.some((prefix) => relative.startsWith(prefix))) return;

  if (request.mode === 'navigate') {
    event.respondWith(networkFirst(request, PAGE_CACHE, OFFLINE_URL));
    return;
  }

  if (relative.startsWith('_next/static/') || relative.startsWith('icons/')) {
    event.respondWith(staleWhileRevalidate(request, STATIC_CACHE));
    return;
  }

  event.respondWith(networkFirst(request, PAGE_CACHE, null));
});
