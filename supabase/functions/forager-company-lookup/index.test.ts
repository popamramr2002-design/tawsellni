import {
  createForagerDeps,
  FORAGER_BASE_URL,
  handleForagerCompanyLookup,
  mapForagerStatus,
  normaliseDomain,
  websiteLookupUrl,
  type ForagerDeps,
} from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

// Test-only placeholders. No real key, account ID or personal data.
const TEST_ACCOUNT_ID = 'test-account';
const TEST_API_KEY = 'test-forager-key';

interface Captured {
  url: string;
  method: string;
  apiKey: string | null;
  contentType: string | null;
  body: unknown;
}

/** A fake fetch that records the request and answers with the given reply. */
function stubFetch(reply: () => Promise<Response> | Response, captured?: Captured[]): typeof fetch {
  return ((input: unknown, init?: RequestInit) => {
    captured?.push({
      url: String(input),
      method: init?.method ?? 'GET',
      apiKey: new Headers(init?.headers).get('X-API-KEY'),
      contentType: new Headers(init?.headers).get('Content-Type'),
      body: typeof init?.body === 'string' ? JSON.parse(init.body) : null,
    });
    return Promise.resolve(reply());
  }) as typeof fetch;
}

function post(body: unknown): Request {
  return new Request('https://example.test/forager-company-lookup', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

function depsWithFetch(fetchImpl: typeof fetch): ForagerDeps {
  return createForagerDeps({
    accountId: TEST_ACCOUNT_ID,
    apiKey: TEST_API_KEY,
    fetchImpl,
  });
}

const websiteReply = {
  id: 42,
  domain: 'example.com',
  tranco_rank: 120,
  similarweb_rank: 200,
  similarweb_traffic: 500000,
  website_technologies: [
    { web_technology_id: 1, name: 'Cloudflare', is_active: true },
    { web_technology_id: 2, name: 'Old Widget', is_active: false },
    { web_technology_id: 3, name: 'React' },
  ],
};

Deno.test('domain input is normalised and invalid values are rejected', () => {
  assertEquals(normaliseDomain('Example.COM'), 'example.com');
  assertEquals(normaliseDomain('https://www.example.com/about?x=1'), 'example.com');
  assertEquals(normaliseDomain('  example.co.uk  '), 'example.co.uk');
  assertEquals(normaliseDomain(''), null);
  assertEquals(normaliseDomain('not a domain'), null);
  assertEquals(normaliseDomain('person@example.com'), null);
  assertEquals(normaliseDomain('localhost'), null);
});

Deno.test('the Forager URL uses the official host and carries the account ID', () => {
  const url = websiteLookupUrl('12345');
  assertEquals(url, `${FORAGER_BASE_URL}/api/12345/datastorage/website_detail_lookup/`);
  assertEquals(url.startsWith('https://api-v2.forager.ai/'), true);
});

Deno.test('a valid company reply returns only public company fields', async () => {
  const captured: Captured[] = [];
  const fetchImpl = stubFetch(
    () => new Response(JSON.stringify(websiteReply), { status: 200 }),
    captured,
  );
  const response = await handleForagerCompanyLookup(post({ domain: 'https://www.Example.com/' }), depsWithFetch(fetchImpl));
  const text = await response.text();

  assertEquals(response.status, 200);
  const body = JSON.parse(text);
  assertEquals(body.ok, true);
  assertEquals(body.company, {
    id: 42,
    domain: 'example.com',
    tranco_rank: 120,
    similarweb_rank: 200,
    similarweb_traffic: 500000,
    technologies: ['Cloudflare', 'React'],
  });

  assertEquals(captured.length, 1);
  assertEquals(captured[0].url, 'https://api-v2.forager.ai/api/test-account/datastorage/website_detail_lookup/');
  assertEquals(captured[0].method, 'POST');
  assertEquals(captured[0].apiKey, TEST_API_KEY);
  assertEquals(captured[0].contentType, 'application/json');
  assertEquals(captured[0].body, { domain: 'example.com' });
  assertEquals(text.includes(TEST_API_KEY), false);
});

Deno.test('an empty 200 body or a 404 is a missing record', async () => {
  const empty = await handleForagerCompanyLookup(
    post({ domain: 'missing.example.com' }),
    depsWithFetch(stubFetch(() => new Response('', { status: 200 }))),
  );
  assertEquals(empty.status, 404);
  assertEquals(await empty.json(), { error: 'not_found' });

  const gone = await handleForagerCompanyLookup(
    post({ domain: 'missing.example.com' }),
    depsWithFetch(stubFetch(() => new Response('{"detail":"Not found."}', { status: 404 }))),
  );
  assertEquals(gone.status, 404);
  assertEquals(await gone.json(), { error: 'not_found' });
});

Deno.test('auth failures do not echo the API key', async () => {
  const unauthorized = await handleForagerCompanyLookup(
    post({ domain: 'example.com' }),
    depsWithFetch(stubFetch(() => new Response('{"detail":"Invalid API key."}', { status: 401 }))),
  );
  const text = await unauthorized.text();
  assertEquals(unauthorized.status, 502);
  assertEquals(JSON.parse(text), { error: 'auth_failed' });
  assertEquals(text.includes(TEST_API_KEY), false);

  const forbidden = await handleForagerCompanyLookup(
    post({ domain: 'example.com' }),
    depsWithFetch(stubFetch(() => new Response('{"detail":"Forbidden."}', { status: 403 }))),
  );
  assertEquals(forbidden.status, 502);
  assertEquals(await forbidden.json(), { error: 'account_forbidden' });
});

Deno.test('exhausted credits and rate limits keep their status codes', async () => {
  const noCredits = await handleForagerCompanyLookup(
    post({ domain: 'example.com' }),
    depsWithFetch(stubFetch(() => new Response('{"detail":"No credits."}', { status: 402 }))),
  );
  assertEquals(noCredits.status, 402);
  assertEquals(await noCredits.json(), { error: 'no_credits' });

  const limited = await handleForagerCompanyLookup(
    post({ domain: 'example.com' }),
    depsWithFetch(stubFetch(() => new Response('{"detail":"Too many requests."}', { status: 429 }))),
  );
  assertEquals(limited.status, 429);
  assertEquals(await limited.json(), { error: 'rate_limited' });
});

Deno.test('a slow Forager reply times out', async () => {
  const slowFetch = ((_input: unknown, init?: RequestInit) => {
    return new Promise<Response>((_resolve, reject) => {
      init?.signal?.addEventListener('abort', () => {
        reject(new DOMException('The signal has been aborted', 'TimeoutError'));
      });
    });
  }) as typeof fetch;
  const deps = createForagerDeps({
    accountId: TEST_ACCOUNT_ID,
    apiKey: TEST_API_KEY,
    fetchImpl: slowFetch,
    timeoutMs: 5,
  });
  const response = await handleForagerCompanyLookup(post({ domain: 'example.com' }), deps);
  assertEquals(response.status, 504);
  assertEquals(await response.json(), { error: 'timeout' });
});

Deno.test('a network error is reported as a bad gateway', async () => {
  const failingFetch = (() => Promise.reject(new TypeError('network down'))) as typeof fetch;
  const response = await handleForagerCompanyLookup(
    post({ domain: 'example.com' }),
    depsWithFetch(failingFetch),
  );
  assertEquals(response.status, 502);
  assertEquals(await response.json(), { error: 'network_error' });
});

Deno.test('missing server-side Forager settings return 503 without any request', async () => {
  const captured: Captured[] = [];
  const fetchImpl = stubFetch(() => new Response('{}', { status: 200 }), captured);
  const noKey = createForagerDeps({ accountId: TEST_ACCOUNT_ID, apiKey: '', fetchImpl });
  const noAccount = createForagerDeps({ accountId: '', apiKey: TEST_API_KEY, fetchImpl });

  const first = await handleForagerCompanyLookup(post({ domain: 'example.com' }), noKey);
  const second = await handleForagerCompanyLookup(post({ domain: 'example.com' }), noAccount);
  assertEquals(first.status, 503);
  assertEquals(await first.json(), { error: 'not_configured' });
  assertEquals(second.status, 503);
  assertEquals(await second.json(), { error: 'not_configured' });
  assertEquals(captured.length, 0);
});

Deno.test('bad input is rejected before any Forager call', async () => {
  const captured: Captured[] = [];
  const deps = depsWithFetch(stubFetch(() => new Response('{}', { status: 200 }), captured));

  const badDomain = await handleForagerCompanyLookup(post({ domain: 'not a domain' }), deps);
  assertEquals(badDomain.status, 422);
  assertEquals(await badDomain.json(), { error: 'invalid_domain' });

  const missingDomain = await handleForagerCompanyLookup(post({}), deps);
  assertEquals(missingDomain.status, 422);

  const badJson = await handleForagerCompanyLookup(
    new Request('https://example.test/forager-company-lookup', {
      method: 'POST',
      body: '{not json',
    }),
    deps,
  );
  assertEquals(badJson.status, 400);
  assertEquals(await badJson.json(), { error: 'invalid_json' });

  const get = await handleForagerCompanyLookup(
    new Request('https://example.test/forager-company-lookup', { method: 'GET' }),
    deps,
  );
  assertEquals(get.status, 405);
  assertEquals(captured.length, 0);
});

Deno.test('documented statuses map to named failures', () => {
  assertEquals(mapForagerStatus(400), 'bad_request');
  assertEquals(mapForagerStatus(401), 'auth_failed');
  assertEquals(mapForagerStatus(402), 'no_credits');
  assertEquals(mapForagerStatus(403), 'account_forbidden');
  assertEquals(mapForagerStatus(404), 'not_found');
  assertEquals(mapForagerStatus(429), 'rate_limited');
  assertEquals(mapForagerStatus(500), 'upstream_error');
});
