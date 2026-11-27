import {
  handleShareRide,
  MAX_SHARE_TOKENS,
  normaliseEgyptianPhone,
  shareLink,
  shareMessage,
  type ShareRideDeps,
  type ShareRideRow,
} from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

function harness(options: { ride?: ShareRideRow | null; sendFails?: boolean } = {}) {
  const saved: string[][] = [];
  const messages: { phone: string; body: string }[] = [];
  const deps: ShareRideDeps = {
    loadRide: () => Promise.resolve(options.ride ?? null),
    saveShare: (_id, tokens) => {
      saved.push(tokens);
      return Promise.resolve();
    },
    sendMessage: (phone, body) => {
      messages.push({ phone, body });
      if (options.sendFails) return Promise.reject(new Error('provider down'));
      return Promise.resolve(false);
    },
    baseUrl: 'https://example.test/',
  };
  return { deps, saved, messages };
}

function post(body: unknown): Request {
  return new Request('https://example.test/share-ride', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

const ride = (tokens: string[] = []): ShareRideRow => ({ id: 'ride-1', shared_with: tokens });

Deno.test('a share creates a UUID token, links it and stores it', async () => {
  const h = harness({ ride: ride() });
  const response = await handleShareRide(post({ ride_id: 'ride-1', contact_phone: '01012345678' }), h.deps);
  const body = await response.json();
  assertEquals(response.status, 201);
  assertEquals(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(body.token), true);
  assertEquals(body.link, shareLink('ride-1', body.token, 'https://example.test/'));
  assertEquals(h.saved, [[body.token]]);
  assertEquals(h.messages.length, 1);
});

Deno.test('an invalid phone number is rejected before anything is written', async () => {
  const h = harness({ ride: ride() });
  const response = await handleShareRide(post({ ride_id: 'ride-1', contact_phone: '12345' }), h.deps);
  assertEquals(response.status, 422);
  assertEquals(h.saved.length, 0);
});

Deno.test('an unknown ride is a 404', async () => {
  const h = harness({ ride: null });
  const response = await handleShareRide(post({ ride_id: 'gone', contact_phone: '01012345678' }), h.deps);
  assertEquals(response.status, 404);
});

Deno.test('the tenth token saturates the list and the next share is refused', async () => {
  const full = Array.from({ length: MAX_SHARE_TOKENS }, (_, i) => `token-${i}`);
  const h = harness({ ride: ride(full) });
  const response = await handleShareRide(post({ ride_id: 'ride-1', contact_phone: '01012345678' }), h.deps);
  assertEquals(response.status, 429);
  assertEquals(h.saved.length, 0);
});

Deno.test('a messaging failure still returns the link', async () => {
  const h = harness({ ride: ride(), sendFails: true });
  const response = await handleShareRide(post({ ride_id: 'ride-1', contact_phone: '01012345678' }), h.deps);
  const body = await response.json();
  assertEquals(response.status, 201);
  assertEquals(body.delivery, 'placeholder_only');
  assertEquals(h.saved.length, 1);
});

Deno.test('local and international Egyptian numbers normalise to 01xxxxxxxxx', () => {
  assertEquals(normaliseEgyptianPhone('01012345678'), '01012345678');
  assertEquals(normaliseEgyptianPhone('+20 101 234 5678'), '01012345678');
  assertEquals(normaliseEgyptianPhone('0020 1012345678'), '01012345678');
  assertEquals(normaliseEgyptianPhone('011'), null);
});

Deno.test('the shared message carries the tracking link', () => {
  assertEquals(shareMessage('https://x/track/r?t=1').includes('https://x/track/r?t=1'), true);
});

Deno.test('a database failure answers 500 with a JSON error, not an exception', async () => {
  const h = harness({ ride: ride() });
  h.deps.loadRide = () => Promise.reject(new Error('db down'));
  const response = await handleShareRide(
    post({ ride_id: 'ride-1', contact_phone: '01012345678' }),
    h.deps,
  );
  const body = await response.json();
  assertEquals(response.status, 500);
  assertEquals(body.error, 'server_error');
  assertEquals(h.saved.length, 0);
});
