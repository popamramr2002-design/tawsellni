// Supabase Edge Function: forager-company-lookup
//
// Looks up one public company by its website domain with the Forager Website
// Details Lookup endpoint (1 credit, free when no website matches).
//
// Server-side only: the API key is read from FORAGER_API_KEY and sent in the
// X-API-KEY header; FORAGER_ACCOUNT_ID goes in the path. Neither value is ever
// echoed to the caller or written to the logs.
//
// Deploy:
//   supabase secrets set FORAGER_API_KEY=... FORAGER_ACCOUNT_ID=...
//   supabase functions deploy forager-company-lookup
// Body:   { "domain": "example.com" }
// Reply:  { "ok": true, "company": { "id", "domain", "tranco_rank",
//           "similarweb_rank", "similarweb_traffic", "technologies" } }

export const FORAGER_BASE_URL = 'https://api-v2.forager.ai';
export const FORAGER_TIMEOUT_MS = 10_000;

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

/** The documented Website lookups fields we use, with no personal data. */
export interface ForagerCompany {
  id: number;
  domain: string;
  tranco_rank: number | null;
  similarweb_rank: number | null;
  similarweb_traffic: number | null;
  technologies: string[];
}

export type ForagerFailure =
  | 'not_configured'
  | 'not_found'
  | 'invalid_response'
  | 'network_error'
  | 'timeout'
  | 'bad_request'
  | 'auth_failed'
  | 'account_forbidden'
  | 'no_credits'
  | 'rate_limited'
  | 'upstream_error';

export type ForagerLookupResult =
  | { ok: true; company: ForagerCompany }
  | { ok: false; error: ForagerFailure; upstreamStatus?: number };

export interface ForagerDeps {
  lookupCompany: (domain: string) => Promise<ForagerLookupResult>;
}

export interface ForagerEnv {
  accountId?: string;
  apiKey?: string;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
  baseUrl?: string;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

/** Accepts a bare domain or a URL and returns the bare lower-case host. */
export function normaliseDomain(raw: string): string | null {
  let value = raw.trim().toLowerCase();
  if (value === '') return null;
  value = value.replace(/^[a-z][a-z0-9+.-]*:\/\//, '');
  value = value.split(/[/?#]/)[0];
  value = value.replace(/^www\./, '');
  if (value.includes('@') || value.includes(':')) return null;
  const label = '[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?';
  if (!new RegExp(`^${label}(\\.${label})+$`).test(value)) return null;
  return value;
}

export function websiteLookupUrl(accountId: string, baseUrl = FORAGER_BASE_URL): string {
  return `${baseUrl.replace(/\/+$/, '')}/api/${encodeURIComponent(accountId)}/datastorage/website_detail_lookup/`;
}

export function mapForagerStatus(status: number): ForagerFailure {
  if (status === 400) return 'bad_request';
  if (status === 401) return 'auth_failed';
  if (status === 402) return 'no_credits';
  if (status === 403) return 'account_forbidden';
  if (status === 404) return 'not_found';
  if (status === 429) return 'rate_limited';
  if (status === 408 || status === 504) return 'timeout';
  return 'upstream_error';
}

function numberOrNull(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

/** Keeps only the documented public website fields. */
export function toForagerCompany(body: Record<string, unknown>): ForagerCompany | null {
  if (typeof body.id !== 'number' || typeof body.domain !== 'string' || body.domain === '') {
    return null;
  }
  const rawTech = Array.isArray(body.website_technologies) ? body.website_technologies : [];
  const technologies = rawTech
    .filter((item): item is Record<string, unknown> => typeof item === 'object' && item !== null)
    .filter((item) => item.is_active !== false && typeof item.name === 'string')
    .map((item) => item.name as string);
  return {
    id: body.id,
    domain: body.domain,
    tranco_rank: numberOrNull(body.tranco_rank),
    similarweb_rank: numberOrNull(body.similarweb_rank),
    similarweb_traffic: numberOrNull(body.similarweb_traffic),
    technologies,
  };
}

/** Reads the two Forager settings from the server-side environment. */
export function readForagerEnv(): ForagerEnv {
  return {
    accountId: Deno.env.get('FORAGER_ACCOUNT_ID'),
    apiKey: Deno.env.get('FORAGER_API_KEY'),
  };
}

/** Builds the Forager client around the runtime fetch and a timeout signal. */
export function createForagerDeps(env: ForagerEnv = readForagerEnv()): ForagerDeps {
  const accountId = (env.accountId ?? '').trim();
  const apiKey = (env.apiKey ?? '').trim();
  const fetchImpl = env.fetchImpl ?? fetch;
  const timeoutMs = env.timeoutMs ?? FORAGER_TIMEOUT_MS;
  const baseUrl = env.baseUrl ?? FORAGER_BASE_URL;

  return {
    async lookupCompany(domain: string): Promise<ForagerLookupResult> {
      if (accountId === '' || apiKey === '') {
        return { ok: false, error: 'not_configured' };
      }

      let response: Response;
      try {
        response = await fetchImpl(websiteLookupUrl(accountId, baseUrl), {
          method: 'POST',
          headers: { 'X-API-KEY': apiKey, 'Content-Type': 'application/json' },
          body: JSON.stringify({ domain }),
          signal: AbortSignal.timeout(timeoutMs),
        });
      } catch (error) {
        const name = (error as { name?: string } | null)?.name;
        if (name === 'TimeoutError' || name === 'AbortError') {
          return { ok: false, error: 'timeout' };
        }
        return { ok: false, error: 'network_error' };
      }

      if (!response.ok) {
        return {
          ok: false,
          error: mapForagerStatus(response.status),
          upstreamStatus: response.status,
        };
      }

      const text = await response.text();
      if (text.trim() === '') return { ok: false, error: 'not_found' };

      let body: unknown;
      try {
        body = JSON.parse(text);
      } catch {
        return { ok: false, error: 'invalid_response' };
      }
      if (typeof body !== 'object' || body === null) {
        return { ok: false, error: 'invalid_response' };
      }
      const company = toForagerCompany(body as Record<string, unknown>);
      if (!company) return { ok: false, error: 'invalid_response' };
      return { ok: true, company };
    },
  };
}

/** Maps a Forager failure to the status this function returns. */
export function failureStatus(error: ForagerFailure): number {
  switch (error) {
    case 'not_found':
      return 404;
    case 'not_configured':
      return 503;
    case 'timeout':
      return 504;
    case 'no_credits':
      return 402;
    case 'rate_limited':
      return 429;
    default:
      return 502;
  }
}

export async function handleForagerCompanyLookup(req: Request, deps: ForagerDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let payload: { domain?: unknown };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const rawDomain = typeof payload.domain === 'string' ? payload.domain : '';
  const domain = normaliseDomain(rawDomain);
  if (!domain) return json({ error: 'invalid_domain' }, 422);

  let result: ForagerLookupResult;
  try {
    result = await deps.lookupCompany(domain);
  } catch (error) {
    // Only the error name is logged: messages can carry request details.
    console.error('forager-company-lookup failed', error instanceof Error ? error.name : 'unknown');
    return json({ error: 'server_error' }, 500);
  }

  if (!result.ok) return json({ error: result.error }, failureStatus(result.error));
  return json({ ok: true, company: result.company });
}

if (import.meta.main) {
  const deps = createForagerDeps(readForagerEnv());
  Deno.serve((req: Request) => handleForagerCompanyLookup(req, deps));
}
