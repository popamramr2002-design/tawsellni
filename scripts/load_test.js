// Load test for Tawsellni (k6). Run: k6 run scripts/load_test.js
// Simulates 1000 concurrent virtual users hitting the Supabase REST API.
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '30s', target: 100 },
    { duration: '1m', target: 500 },
    { duration: '2m', target: 1000 },
    { duration: '1m', target: 1000 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    http_req_duration: ['p(95)<2000'],
    http_req_failed: ['rate<0.05'],
  },
};

const SUPABASE_URL = __ENV.SUPABASE_URL || 'https://your-project.supabase.co';
const ANON_KEY = __ENV.SUPABASE_ANON_KEY || '';

export default function () {
  const headers = { apikey: ANON_KEY, Authorization: `Bearer ${ANON_KEY}` };

  // 1. Read services (home screen)
  const r1 = http.get(`${SUPABASE_URL}/rest/v1/services?select=id,code,name&active=eq.true`, { headers });
  check(r1, { 'services 200': (r) => r.status === 200 });

  // 2. Read governorates (booking screen)
  const r2 = http.get(`${SUPABASE_URL}/rest/v1/governorates?select=id,name_ar&active=eq.true`, { headers });
  check(r2, { 'governorates 200': (r) => r.status === 200 });

  // 3. Read notifications (unread badge)
  const r3 = http.get(`${SUPABASE_URL}/rest/v1/notifications?select=id&read_at=is.null&limit=5`, { headers });
  check(r3, { 'notifications ok': (r) => r.status === 200 || r.status === 401 });

  sleep(1);
}
