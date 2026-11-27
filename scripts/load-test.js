// k6 load test — STAGING ONLY (F12). See docs/LOAD_TESTING.md.
//
//   k6 run -e BASE_URL=... -e ANON_KEY=... -e ACCESS_TOKEN=... scripts/load-test.js
//
// Read-only traffic: browsing catalogues, listing open requests and the health
// endpoint. Mutating flows (create ride, accept, SOS) belong to the E2E
// scenarios in supabase/E2E_SCENARIOS.md.
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'http://localhost:54321';
const ANON_KEY = __ENV.ANON_KEY || '';
const ACCESS_TOKEN = __ENV.ACCESS_TOKEN || '';

export const options = {
  stages: [
    { duration: '1m', target: 100 },
    { duration: '3m', target: 1000 },
    { duration: '5m', target: 1000 },
    { duration: '1m', target: 0 },
  ],
  thresholds: {
    http_req_duration: ['p(95)<500'],
    http_req_failed: ['rate<0.01'],
  },
};

const headers = {
  apikey: ANON_KEY,
  Authorization: `Bearer ${ACCESS_TOKEN || ANON_KEY}`,
  'Content-Type': 'application/json',
};

export default function () {
  const governorates = http.get(
    `${BASE_URL}/rest/v1/governorates?select=id,code,name_ar&active=eq.true`,
    { headers, tags: { name: 'governorates' } },
  );
  check(governorates, { 'governorates 200': (r) => r.status === 200 });

  const requests = http.get(
    `${BASE_URL}/rest/v1/requests?status=eq.searching&select=id&limit=20`,
    { headers, tags: { name: 'open_requests' } },
  );
  check(requests, { 'requests 200': (r) => r.status === 200 });

  if (__ITER % 10 === 0) {
    const health = http.get(`${BASE_URL}/functions/v1/health`, {
      headers,
      tags: { name: 'health' },
    });
    // 503 is a valid, meaningful answer (degraded), not a failed request.
    check(health, { 'health answered': (r) => r.status === 200 || r.status === 503 });
  }

  sleep(1);
}
