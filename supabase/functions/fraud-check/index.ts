// F13 — fraud evaluation endpoint.
//
// The dashboard (or a scheduled job) posts a user id; the function loads the
// counts it needs, applies the shared rules and writes one open `fraud_alerts`
// row per rule (the partial unique index in 0045 dedupes repeats). It runs with
// the service role: no client may decide its own fraud status.

import {
  evaluateAll,
  type FraudSignal,
  type FraudSnapshot,
} from '../_shared/fraud_rules.ts';
import { createUpstashStore, rateLimit } from '../_shared/rate_limit.ts';

export interface FraudDeps {
  /** Null when the caller is not allowed to ask about this user. */
  authenticate: (req: Request) => Promise<string | null>;
  loadSnapshot: (userId: string) => Promise<FraudSnapshot>;
  saveAlerts: (userId: string, signals: FraudSignal[]) => Promise<number>;
  now?: () => Date;
}

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

export async function handleFraudCheck(req: Request, deps: FraudDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  // Rate limit before parsing: an unauthenticated flood must cost almost nothing.
  const store = await createUpstashStore((name) => Deno.env.get(name));
  const limited = await rateLimit(store, `rl:fraud-check:${clientKey(req)}`, 30, 60);
  if (!limited.ok) return json({ error: 'rate_limited' }, 429);

  const userId = await deps.authenticate(req);
  if (userId === null) return json({ error: 'unauthorized' }, 401);

  const snapshot = await deps.loadSnapshot(userId);
  const signals = evaluateAll(snapshot);
  const saved = signals.length === 0 ? 0 : await deps.saveAlerts(userId, signals);
  return json({
    user_id: userId,
    signals,
    saved,
    checked_at: (deps.now ?? (() => new Date()))().toISOString(),
  });
}

function clientKey(req: Request): string {
  return req.headers.get('x-forwarded-for')?.split(',')[0].trim() ?? 'unknown';
}

if (import.meta.main) {
  const baseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

  const rest = async (path: string): Promise<Response> =>
    fetch(`${baseUrl}/rest/v1/${path}`, {
      headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` },
    });

  Deno.serve((req: Request) =>
    handleFraudCheck(req, {
      authenticate: async (request: Request) => {
        const header = request.headers.get('authorization') ?? '';
        const token = header.replace(/^Bearer\s+/i, '');
        if (token.length === 0) return null;
        const response = await fetch(`${baseUrl}/auth/v1/user`, {
          headers: { apikey: serviceKey, Authorization: `Bearer ${token}` },
        });
        if (!response.ok) return null;
        const body = await response.json() as { id?: string; role?: string };
        if (!body.id) return null;
        // Only an admin may ask about somebody else; a user may ask about self.
        const profile = await rest(`users?id=eq.${encodeURIComponent(body.id)}&select=role`);
        const rows = await profile.json() as Array<{ role?: string }>;
        return rows[0]?.role === 'admin' ? (new URL(request.url).searchParams.get('user_id') ?? body.id) : body.id;
      },
      loadSnapshot: async (userId: string) => {
        const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
        const rides = await rest(
          `requests?rider_id=eq.${encodeURIComponent(userId)}&created_at=gte.${since}&select=id`,
        );
        const rideRows = await rides.json() as unknown[];
        return { ridesLastHour: rideRows.length };
      },
      saveAlerts: async (userId: string, signals: FraudSignal[]) => {
        const response = await fetch(`${baseUrl}/rest/v1/fraud_alerts`, {
          method: 'POST',
          headers: {
            apikey: serviceKey,
            Authorization: `Bearer ${serviceKey}`,
            'Content-Type': 'application/json',
            Prefer: 'resolution=ignore-duplicates,return=representation',
          },
          body: JSON.stringify(signals.map((signal) => ({
            user_id: userId,
            rule: signal.rule,
            severity: signal.severity,
            details: signal.details,
          }))),
        });
        if (!response.ok) return 0;
        return ((await response.json()) as unknown[]).length;
      },
    }));
}
