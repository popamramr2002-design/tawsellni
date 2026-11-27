import { buildHealthReport, handleHealth, type HealthDeps } from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

function deps(overrides: Partial<HealthDeps> = {}): HealthDeps {
  return {
    pingDb: () => Promise.resolve(true),
    pingRealtime: () => Promise.resolve(true),
    pingStorage: () => Promise.resolve(true),
    now: () => new Date('2026-11-26T10:00:00.000Z'),
    ...overrides,
  };
}

Deno.test('all three dependencies up → 200 healthy', async () => {
  const response = await handleHealth(new Request('https://x/health'), deps());
  assertEquals(response.status, 200);
  const body = await response.json() as Record<string, unknown>;
  assertEquals(body.status, 'healthy');
  assertEquals(body.timestamp, '2026-11-26T10:00:00.000Z');
  assertEquals(body.checks, { db: true, realtime: true, storage: true });
});

Deno.test('a failing dependency → 503 degraded, and a throw counts as down', async () => {
  const response = await handleHealth(
    new Request('https://x/health'),
    deps({ pingStorage: () => Promise.reject(new Error('down')) }),
  );
  assertEquals(response.status, 503);
  const body = await response.json() as Record<string, unknown>;
  assertEquals(body.status, 'degraded');
  assertEquals((body.checks as Record<string, boolean>).storage, false);
});

Deno.test('rejects a non-GET method and reports the report shape', async () => {
  const response = await handleHealth(
    new Request('https://x/health', { method: 'POST' }),
    deps(),
  );
  assertEquals(response.status, 405);
  const report = await buildHealthReport(deps({ pingDb: () => Promise.resolve(false) }));
  assertEquals(report.status, 'degraded');
  assertEquals(report.checks.db, false);
});
