import {
  handleTriggerSos,
  sosMessage,
  type AlertRow,
  type RideRow,
  type SosDeps,
} from './index.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

interface Harness {
  deps: SosDeps;
  alerts: Omit<AlertRow, 'id'>[];
  messages: { phone: string; body: string }[];
  adminCalls: number;
}

function harness(options: { ride?: RideRow | null; sendFails?: boolean } = {}): Harness {
  const alerts: Omit<AlertRow, 'id'>[] = [];
  const messages: { phone: string; body: string }[] = [];
  const state = { adminCalls: 0 };
  return {
    alerts,
    messages,
    get adminCalls() {
      return state.adminCalls;
    },
    deps: {
      loadRide: () => Promise.resolve(options.ride ?? null),
      createAlert: (input) => {
        alerts.push(input);
        return Promise.resolve({ ...input, id: 'alert-1' });
      },
      notifyAdmins: () => {
        state.adminCalls += 1;
        return Promise.resolve(1);
      },
      sendMessage: (phone, body) => {
        messages.push({ phone, body });
        if (options.sendFails) return Promise.reject(new Error('provider down'));
        return Promise.resolve(false);
      },
    },
  };
}

function post(body: unknown): Request {
  return new Request('https://example.test/trigger-sos', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

const ride: RideRow = {
  id: 'ride-1',
  user_id: 'user-1',
  contacts: [
    { name: 'منى', phone: '01012345678' },
    { name: 'خالد', phone: '01198765432' },
  ],
};

Deno.test('an SOS writes the alert and notifies every trusted contact', async () => {
  const h = harness({ ride });
  const response = await handleTriggerSos(
    post({ ride_id: 'ride-1', lat: 30.04, lng: 31.23 }),
    h.deps,
  );
  const body = await response.json();
  assertEquals(response.status, 201);
  assertEquals(body.ok, true);
  assertEquals(body.alert_id, 'alert-1');
  assertEquals(body.contacts_notified, 2);
  assertEquals(h.alerts.length, 1);
  assertEquals(h.messages.length, 2);
  assertEquals(h.adminCalls, 1);
});

Deno.test('a messaging failure still records the alert and answers 201', async () => {
  const h = harness({ ride, sendFails: true });
  const response = await handleTriggerSos(
    post({ ride_id: 'ride-1', lat: 30.04, lng: 31.23 }),
    h.deps,
  );
  const body = await response.json();
  assertEquals(response.status, 201);
  assertEquals(body.sms_queued, false);
  assertEquals(body.delivery, 'placeholder_only');
  assertEquals(h.alerts.length, 1);
});

Deno.test('coordinates outside Egypt-range bounds are rejected', async () => {
  const h = harness({ ride });
  const response = await handleTriggerSos(post({ ride_id: 'ride-1', lat: 500, lng: 31.23 }), h.deps);
  assertEquals(response.status, 422);
  assertEquals(h.alerts.length, 0);
});

Deno.test('an unknown ride is a 404 and writes nothing', async () => {
  const h = harness({ ride: null });
  const response = await handleTriggerSos(
    post({ ride_id: 'missing', lat: 30, lng: 31 }),
    h.deps,
  );
  assertEquals(response.status, 404);
  assertEquals(h.alerts.length, 0);
});

Deno.test('the SOS message names the rider and the ride', () => {
  const message = sosMessage('منى', 'ride-1');
  assertEquals(message.includes('منى'), true);
  assertEquals(message.includes('ride-1'), true);
});

Deno.test('a database failure answers 500 with a JSON error, not an exception', async () => {
  const h = harness({ ride });
  h.deps.loadRide = () => Promise.reject(new Error('db down'));
  const response = await handleTriggerSos(
    post({ ride_id: 'ride-1', lat: 30.04, lng: 31.23 }),
    h.deps,
  );
  const body = await response.json();
  assertEquals(response.status, 500);
  assertEquals(body.error, 'server_error');
  assertEquals(h.alerts.length, 0);
});
