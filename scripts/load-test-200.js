// k6 load test — 200 VU staging test.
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
        { duration: '3m', target: 200 },
        { duration: '2m', target: 200 },
        { duration: '1m', target: 0 },
      ],
    },
    captain: CAPTAIN_TOKEN
      ? {
          executor: 'ramping-vus',
          exec: 'captain',
          startVUs: 0,
          stages: [
            { duration: '1m', target: 20 },
            { duration: '3m', target: 50 },
            { duration: '2m', target: 50 },
            { duration: '1m', target: 0 },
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
    check(health, { 'health answered': (r) => r.status === 200 || r.status === 503 });
  }

  sleep(1);
}

export function captain() {
  const h = headers(CAPTAIN_TOKEN);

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
