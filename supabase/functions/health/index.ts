// F12 — health check for uptime monitors and the admin dashboard.
//
// One request answers three questions: can we reach Postgres (PostgREST), is the
// realtime endpoint up, and is Storage answering. A 200 means healthy, 503 means
// degraded; the body says which dependency failed so the alert is actionable.
// No secret is returned, and the probes are GETs with the service key supplied
// by the platform, never by the caller.

export interface HealthDeps {
  pingDb: () => Promise<boolean>;
  pingRealtime: () => Promise<boolean>;
  pingStorage: () => Promise<boolean>;
  now?: () => Date;
}

export interface HealthReport {
  status: 'healthy' | 'degraded';
  checks: Record<string, boolean>;
  timestamp: string;
}

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
};

export async function buildHealthReport(deps: HealthDeps): Promise<HealthReport> {
  const [db, realtime, storage] = await Promise.all([
    safePing(deps.pingDb),
    safePing(deps.pingRealtime),
    safePing(deps.pingStorage),
  ]);
  const checks = { db, realtime, storage };
  return {
    status: db && realtime && storage ? 'healthy' : 'degraded',
    checks,
    timestamp: (deps.now ?? (() => new Date()))().toISOString(),
  };
}

async function safePing(ping: () => Promise<boolean>): Promise<boolean> {
  try {
    return await ping();
  } catch {
    return false;
  }
}

export async function handleHealth(req: Request, deps: HealthDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'GET') {
    return new Response(JSON.stringify({ error: 'method_not_allowed' }), {
      status: 405,
      headers: { ...cors, 'Content-Type': 'application/json' },
    });
  }
  const report = await buildHealthReport(deps);
  return new Response(JSON.stringify(report), {
    status: report.status === 'healthy' ? 200 : 503,
    headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

/** Probes the three platform endpoints with the function's own credentials. */
export function httpHealthDeps(
  baseUrl: string,
  apiKey: string,
  fetchImpl: typeof fetch = fetch,
): HealthDeps {
  const probe = async (path: string): Promise<boolean> => {
    const response = await fetchImpl(`${baseUrl}${path}`, {
      headers: { apikey: apiKey, Authorization: `Bearer ${apiKey}` },
    });
    return response.status < 500;
  };
  return {
    pingDb: () => probe('/rest/v1/'),
    pingRealtime: () => probe('/realtime/v1/'),
    pingStorage: () => probe('/storage/v1/bucket'),
  };
}

if (import.meta.main) {
  const baseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const apiKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  Deno.serve((req: Request) => handleHealth(req, httpHealthDeps(baseUrl, apiKey)));
}
