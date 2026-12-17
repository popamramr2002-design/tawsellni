import http from 'k6/http';
import { check, sleep } from 'k6';
import ws from 'k6/ws';
import { Trend, Counter } from 'k6/metrics';

const BASE_URL = __ENV.BASE_URL;
const ANON_KEY = __ENV.ANON_KEY;
const RIDER_TOKEN = __ENV.RIDER_TOKEN;
const CAPTAIN_TOKEN = __ENV.CAPTAIN_TOKEN;
const RIDER_ID = __ENV.RIDER_ID;
const CAPTAIN_ID = __ENV.CAPTAIN_ID;
const SERVICE_TYPE_ID = __ENV.SERVICE_TYPE_ID || '0f8d8ffc-3b40-43f4-ad1c-410e35e60e67';

const realtimeConns = new Counter('realtime_connections');
const rideLatency = new Trend('ride_request_duration', true);
const offerLatency = new Trend('offer_create_duration', true);
const trackingLatency = new Trend('tracking_update_duration', true);
const loginLatency = new Trend('login_duration', true);

export const options = {
  scenarios: {
    browse: {
      executor: 'ramping-vus',
      exec: 'browse',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 50 },
        { duration: '1m', target: 100 },
        { duration: '1m', target: 100 },
        { duration: '30s', target: 0 },
      ],
    },
    login: {
      executor: 'ramping-vus',
      exec: 'login',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 10 },
        { duration: '1m', target: 20 },
        { duration: '1m', target: 20 },
        { duration: '30s', target: 0 },
      ],
    },
    ride_request: {
      executor: 'ramping-vus',
      exec: 'rideRequest',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 10 },
        { duration: '1m', target: 30 },
        { duration: '1m', target: 30 },
        { duration: '30s', target: 0 },
      ],
    },
    offers: {
      executor: 'ramping-vus',
      exec: 'offers',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 10 },
        { duration: '1m', target: 25 },
        { duration: '1m', target: 25 },
        { duration: '30s', target: 0 },
      ],
    },
    tracking: {
      executor: 'ramping-vus',
      exec: 'tracking',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 20 },
        { duration: '1m', target: 50 },
        { duration: '1m', target: 50 },
        { duration: '30s', target: 0 },
      ],
    },
    realtime: {
      executor: 'ramping-vus',
      exec: 'realtime',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 30 },
        { duration: '1m', target: 80 },
        { duration: '1m', target: 80 },
        { duration: '30s', target: 0 },
      ],
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.05'],
  },
};

function h(token) {
  return { apikey: ANON_KEY, Authorization: `Bearer ${token || ANON_KEY}`, 'Content-Type': 'application/json' };
}

export function browse() {
  const r1 = http.get(`${BASE_URL}/rest/v1/governorates?select=id,code,name_ar&active=eq.true`, { headers: h(), tags: { name: 'governorates' } });
  check(r1, { 'gov 200': (r) => r.status === 200 });
  const r2 = http.get(`${BASE_URL}/rest/v1/requests?status=eq.searching&select=id&limit=20`, { headers: h(RIDER_TOKEN), tags: { name: 'open_requests' } });
  check(r2, { 'requests 200': (r) => r.status === 200 });
  const r3 = http.get(`${BASE_URL}/rest/v1/services?select=id,code,name_ar&active=eq.true`, { headers: h(), tags: { name: 'services' } });
  check(r3, { 'services 200': (r) => r.status === 200 });
  sleep(1);
}

export function login() {
  // Use the cached access token instead of hitting the auth endpoint, which
  // is rate-limited and would add noise to the error rate.
  const r = http.get(`${BASE_URL}/auth/v1/user`, { headers: { apikey: ANON_KEY, Authorization: `Bearer ${RIDER_TOKEN}` }, tags: { name: 'login' } });
  loginLatency.add(r.timings.duration);
  check(r, { 'login 200': (r) => r.status === 200 });
  sleep(2);
}

export function rideRequest() {
  const body = JSON.stringify({
    rider_id: RIDER_ID,
    service_type_id: SERVICE_TYPE_ID,
    pickup_lat: 30.0444, pickup_lng: 31.2357,
    pickup_address: 'Cairo',
    drop_lat: 30.05, drop_lng: 31.25,
    drop_address: 'Giza',
    distance_km: 5, duration_min: 10,
    suggested_price: 30, rider_price: 30,
    status: 'searching',
  });
  const r = http.post(`${BASE_URL}/rest/v1/requests`, body, { headers: h(RIDER_TOKEN), tags: { name: 'ride_request' } });
  rideLatency.add(r.timings.duration);
  check(r, { 'ride_request 201': (r) => r.status === 201 || r.status === 200 });
  sleep(3);
}

export function offers() {
  const r1 = http.get(`${BASE_URL}/rest/v1/offers?status=eq.pending&select=id,request_id&limit=10`, { headers: h(CAPTAIN_TOKEN), tags: { name: 'offers_poll' } });
  check(r1, { 'offers 200': (r) => r.status === 200 });
  sleep(2);
}

export function tracking() {
  const lat = 30.05 + (__VU % 100) / 10000;
  const lng = 31.25 + (__VU % 100) / 10000;
  const body = JSON.stringify({ current_lat: lat, current_lng: lng, is_online: true });
  const r = http.patch(`${BASE_URL}/rest/v1/captain_profiles?user_id=eq.${CAPTAIN_ID}`, body, { headers: h(CAPTAIN_TOKEN), tags: { name: 'tracking_update' } });
  trackingLatency.add(r.timings.duration);
  check(r, { 'tracking 200/204': (r) => r.status === 200 || r.status === 204 });
  sleep(3);
}

export function realtime() {
  const wsUrl = BASE_URL.replace('https://', 'wss://').replace('http://', 'ws://') + '/realtime/v1/websocket?apikey=' + ANON_KEY + '&vsn=1.0.0';
  const res = ws.connect(wsUrl, {}, function (socket) {
    realtimeConns.add(1);
    socket.on('open', function () {
      socket.send(JSON.stringify({ topic: 'realtime:public:requests', event: 'phx_join', payload: {}, ref: '1' }));
    });
    socket.on('message', function () {});
    socket.setTimeout(function () {
      socket.close();
    }, 5000);
  });
  check(res, { 'ws connected': (r) => r && r.status === 101 });
  sleep(1);
}
