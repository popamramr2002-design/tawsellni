import {
  evaluatePin,
  handleValidatePin,
  LOCK_SECONDS,
  MAX_ATTEMPTS,
  type PinState,
  type RidePinRow,
  type ValidatePinDeps,
} from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

function deps(
  ride: RidePinRow | null,
  saved: PinState[] = [],
  now: Date = new Date('2026-11-21T10:00:00Z'),
): ValidatePinDeps {
  return {
    loadRide: () => Promise.resolve(ride),
    savePinState: (_id, state) => {
      saved.push(state);
      return Promise.resolve();
    },
    now: () => now,
  };
}

function post(body: unknown): Request {
  return new Request('https://example.test/validate-pin', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

const ride = (overrides: Partial<RidePinRow> = {}): RidePinRow => ({
  id: 'ride-1',
  ride_pin: '1234',
  ride_pin_attempts: 0,
  ride_pin_locked_until: null,
  ...overrides,
});

Deno.test('a correct PIN returns valid and clears the counter', async () => {
  const saved: PinState[] = [];
  const response = await handleValidatePin(
    post({ ride_id: 'ride-1', pin: '1234' }),
    deps(ride({ ride_pin_attempts: 2 }), saved),
  );
  const body = await response.json();
  assertEquals(response.status, 200);
  assertEquals(body.valid, true);
  assertEquals(body.locked, false);
  assertEquals(saved, [{ attempts: 0, lockedUntil: null }]);
});

Deno.test('a wrong PIN increments the counter without locking below the limit', async () => {
  const saved: PinState[] = [];
  const response = await handleValidatePin(
    post({ ride_id: 'ride-1', pin: '0000' }),
    deps(ride(), saved),
  );
  const body = await response.json();
  assertEquals(body.valid, false);
  assertEquals(body.locked, false);
  assertEquals(body.attempts_left, MAX_ATTEMPTS - 1);
  assertEquals(saved, [{ attempts: 1, lockedUntil: null }]);
});

Deno.test('the third wrong PIN locks the ride for a minute', async () => {
  const saved: PinState[] = [];
  const now = new Date('2026-11-21T10:00:00Z');
  const response = await handleValidatePin(
    post({ ride_id: 'ride-1', pin: '0000' }),
    deps(ride({ ride_pin_attempts: MAX_ATTEMPTS - 1 }), saved, now),
  );
  const body = await response.json();
  assertEquals(body.locked, true);
  assertEquals(body.attempts_left, 0);
  assertEquals(
    new Date(body.locked_until).getTime(),
    now.getTime() + LOCK_SECONDS * 1000,
  );
});

Deno.test('a locked ride rejects even the correct PIN', async () => {
  const now = new Date('2026-11-21T10:00:00Z');
  const decision = evaluatePin({
    expected: '1234',
    provided: '1234',
    state: { attempts: 0, lockedUntil: new Date(now.getTime() + 30_000).toISOString() },
    now,
  });
  assertEquals(decision.valid, false);
  assertEquals(decision.locked, true);
  assertEquals(decision.reason, 'locked');
});

Deno.test('a lock that already expired allows a new attempt', async () => {
  const now = new Date('2026-11-21T10:00:00Z');
  const decision = evaluatePin({
    expected: '1234',
    provided: '1234',
    state: { attempts: 0, lockedUntil: new Date(now.getTime() - 1_000).toISOString() },
    now,
  });
  assertEquals(decision.valid, true);
  assertEquals(decision.locked, false);
});

Deno.test('a malformed payload is rejected before hitting the database', async () => {
  let loaded = false;
  const response = await handleValidatePin(post({ ride_id: '', pin: '12' }), {
    loadRide: () => {
      loaded = true;
      return Promise.resolve(null);
    },
    savePinState: () => Promise.resolve(),
  });
  assertEquals(response.status, 422);
  assertEquals(loaded, false);
});

Deno.test('a missing ride is a 404', async () => {
  const response = await handleValidatePin(post({ ride_id: 'nope', pin: '1234' }), deps(null));
  assertEquals(response.status, 404);
});

Deno.test('a database failure answers 500 with a JSON error, not an exception', async () => {
  const response = await handleValidatePin(post({ ride_id: 'ride-1', pin: '1234' }), {
    loadRide: () => Promise.reject(new Error('db down')),
    savePinState: () => Promise.resolve(),
  });
  const body = await response.json();
  assertEquals(response.status, 500);
  assertEquals(body.error, 'server_error');
});
