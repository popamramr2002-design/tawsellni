import { evaluateAll, type FraudSignal } from '../_shared/fraud_rules.ts';
import { handleFraudCheck, type FraudDeps } from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

Deno.test('the rules fire at the same thresholds as the Dart copy', () => {
  const triggered = evaluateAll({
    ridesLastHour: 11,
    accountsOnSameIp: 5,
    cancelledTrips: 4,
    totalTrips: 10,
    rating: 3.0,
    ratedTrips: 10,
    failedPaymentsLastHour: 4,
  });
  assertEquals(
    triggered.map((signal) => signal.rule).sort(),
    ['captain_cancel_rate', 'failed_payments', 'low_rating', 'ride_velocity', 'shared_ip'],
  );
  assertEquals(evaluateAll({ ridesLastHour: 10, rating: 4.9, ratedTrips: 100 }), []);
});

Deno.test('an unauthenticated request is rejected before any read', async () => {
  let loaded = 0;
  const deps: FraudDeps = {
    authenticate: () => Promise.resolve(null),
    loadSnapshot: () => {
      loaded++;
      return Promise.resolve({});
    },
    saveAlerts: () => Promise.resolve(0),
  };
  const response = await handleFraudCheck(
    new Request('https://x/fraud-check', { method: 'POST' }),
    deps,
  );
  assertEquals(response.status, 401);
  assertEquals(loaded, 0);
});

Deno.test('signals are saved and returned with the user id', async () => {
  const saved: FraudSignal[][] = [];
  const deps: FraudDeps = {
    authenticate: () => Promise.resolve('user-1'),
    loadSnapshot: () => Promise.resolve({ ridesLastHour: 25 }),
    saveAlerts: (_userId, signals) => {
      saved.push(signals);
      return Promise.resolve(signals.length);
    },
    now: () => new Date('2026-11-26T10:00:00.000Z'),
  };
  const response = await handleFraudCheck(
    new Request('https://x/fraud-check', { method: 'POST' }),
    deps,
  );
  assertEquals(response.status, 200);
  const body = await response.json() as Record<string, unknown>;
  assertEquals(body.user_id, 'user-1');
  assertEquals(body.saved, 1);
  assertEquals(saved[0][0].rule, 'ride_velocity');
});
