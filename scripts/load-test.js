// k6 load test — STAGING ONLY (F12). See docs/LOAD_TESTING.md.
//
//   k6 run -e BASE_URL=... -e ANON_KEY=... -e ACCESS_TOKEN=... \
//          -e CAPTAIN_TOKEN=... scripts/load-test.js
//
// Two scenarios:
//   browse  — rider traffic: catalogues, open requests, health.
//   captain — the write every captain sends every 3 s: a location update,
//             then a check for the offers the dispatcher made nearby.
//
// The mutating half only runs when CAPTAIN_TOKEN is supplied, so the script can
// never touch a database with nobody's test captain behind it.
import http from 'k6/http';
import { check, sleep } from 'k6';
import { Trend } from 'k6/metrics';

const BASE_URL = __ENV.BASE_URL || 'http://localhost:54321';
const ANON_KEY = __ENV.ANON_KEY || '';
const ACCESS_TOKEN = __ENV.ACCESS_TOKEN || '';
const CAPTAIN_TOKEN = __ENV.CAPTAIN_TOKEN || '';

const locationLatency = new Trend('location_update_duration', true);
const offerLatency = new Trend('offers_poll_duration', true);

export const options = {
  scenarios: {
    browse: {
      executor: 'ramping-vus',
      exec: 'browse',
      startVUs: 0,
      stages: [
        { duration: '2m', target: 100 },
        { duration: '5m', target: 1000 },
        { duration: '10m', target: 5000 },
        { duration: '10m', target: 5000 },
        { duration: '3m', target: 0 },
      ],
    },
    // A tenth of the fleet: 500 captains, each pinging every 3 s. Kept in its
    // own scenario so its latency never pollutes the browse percentiles.
    captain: CAPTAIN_TOKEN
      ? {
          executor: 'ramping-vus',
          exec: 'captain',
          startVUs: 0,
          stages: [
            { duration: '2m', target: 50 },
            { duration: '5m', target: 250 },
            { duration: '10m', target: 500 },
            { duration: '10m', target: 500 },
            { duration: '3m', target: 0 },
          ],
        }
      : undefined,
  },
  thresholds: {
    'http_req_duration{name:location_update}': ['p(95)<200'],
    'http_req_duration{name:open_requests}': ['p(95)<500'],
    'http_req_duration{name:offers_poll}': ['p(95)<300'],
    http_req_failed: ['rate<0.01'],
  },
};

function headers(token) {
  return {
    apikey: ANON_KEY,
    Authorization: `Bearer ${token || ANON_KEY}`,
    'Content-Type': 'application/json',
  };
}

export function browse() {
  const h = headers(ACCESS_TOKEN);

  const governorates = http.get(
    `${BASE_URL}/rest/v1/governorates?select=id,code,name_ar&active=eq.true`,
    { headers: h, tags: { name: 'governorates' } },
  );
  check(governorates, { 'governorates 200': (r) => r.status === 200 });

  const requests = http.get(
    `${BASE_URL}/rest/v1/requests?status=eq.searching&select=id&limit=20`,
    { headers: h, tags: { name: 'open_requests' } },
  );
  check(requests, { 'requests 200': (r) => r.status === 200 });

  if (__ITER % 10 === 0) {
    const health = http.get(`${BASE_URL}/functions/v1/health`, {
      headers: h,
      tags: { name: 'health' },
    });
    // 503 is a valid, meaningful answer (degraded), not a failed request.
    check(health, { 'health answered': (r) => r.status === 200 || r.status === 503 });
  }

  sleep(1);
}

export function captain() {
  const h = headers(CAPTAIN_TOKEN);

  // 30.05 / 31.25 is central Cairo. `current_location` is a generated column,
  // so the write is the pair `current_lat` / `current_lng`.
  const lat = 30.05 + (__VU % 100) / 10000;
  const lng = 31.25 + (__VU % 100) / 10000;
  const update = http.patch(
    `${BASE_URL}/rest/v1/captain_profiles?user_id=eq.${__ENV.CAPTAIN_ID || ''}`,
    JSON.stringify({ current_lat: lat, current_lng: lng }),
    { headers: h, tags: { name: 'location_update' } },
  );
  locationLatency.add(update.timings.duration);
  check(update, { 'location update 204/200': (r) => r.status === 204 || r.status === 200 });

  const offers = http.get(
    `${BASE_URL}/rest/v1/offers?status=eq.pending&select=id,request_id&limit=10`,
    { headers: h, tags: { name: 'offers_poll' } },
  );
  offerLatency.add(offers.timings.duration);
  check(offers, { 'offers 200': (r) => r.status === 200 });

  sleep(3);
}
