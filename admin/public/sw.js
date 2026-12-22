/* Tawsellni admin — service worker.
 *
 * Two jobs: make the panel installable (and keep the install from dying in a
 * tunnel), and raise the OTP alert when a push arrives with the panel closed.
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
 *
 * A third rule it never breaks: every push event ends in a visible notification.
 * Chrome counts a push that shows nothing as abuse and revokes the permission,
 * so even a payload it cannot parse produces the fallback below.
 */
const VERSION = 'v2';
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

/* --------------------------------------------------------------- push ---- */

/** The notification a push asks for, with sane defaults for a broken payload. */
function readPush(event) {
  const fallback = { title: 'عمهم', body: 'في حاجة جديدة في لوحة التحكم.', url: 'otp/' };
  if (!event.data) return fallback;
  try {
    const parsed = event.data.json();
    if (!parsed || typeof parsed !== 'object') return fallback;
    return {
      ...fallback,
      ...parsed,
      title: typeof parsed.title === 'string' && parsed.title ? parsed.title : fallback.title,
      body: typeof parsed.body === 'string' ? parsed.body : fallback.body,
    };
  } catch {
    // Not JSON (or not a push payload we wrote): still show something.
    return fallback;
  }
}

self.addEventListener('push', (event) => {
  const payload = readPush(event);
  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      icon: `${SCOPE}icons/icon-192.png`,
      badge: `${SCOPE}icons/icon-192.png`,
      lang: 'ar',
      dir: 'rtl',
      // One live notification per kind of alert: a second OTP request replaces
      // the first instead of stacking two on the lock screen.
      tag: typeof payload.tag === 'string' && payload.tag ? payload.tag : 'tawsellni',
      renotify: true,
      // Android may ignore this, and that is fine: the notification still shows.
      requireInteraction: true,
      data: {
        url: typeof payload.url === 'string' ? payload.url : 'otp/',
        requestId: payload.request_id ?? null,
      },
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  // The payload carries a path relative to the worker's scope ('otp/'), so the
  // same notification opens /tawsellni/otp/ on Pages and /otp/ anywhere else.
  const path = String(event.notification.data?.url || 'otp/').replace(/^\/+/, '');
  const target = new URL(path, self.registration.scope).href;

  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      for (const client of windows) {
        if (!client.url.startsWith(self.registration.scope)) continue;
        // The panel is already open: bring it forward and move it to the page
        // the alert is about, rather than opening a second copy.
        await client.focus();
        if (typeof client.navigate === 'function') {
          try {
            await client.navigate(target);
          } catch {
            /* the tab navigates on its next load instead */
          }
        }
        return;
      }
      await self.clients.openWindow(target);
    })(),
  );
});
