// Supabase Edge Function: trigger-sos
//
// The rider (or the captain, on a route deviation) presses SOS. This function
// writes the `emergency_alerts` row (migration 0024), tries to notify the
// trusted contacts and raises an admin notification.
//
// Messaging is a PLACEHOLDER: no Twilio/Meta call is made, the payload is only
// logged and the reply says so (`sms_queued: false`). See tech_debt.md DEBT-007.
//
// Deploy: supabase functions deploy trigger-sos
// Body:   { "ride_id": uuid, "lat": number, "lng": number, "note"?: string }
// Reply:  { "ok": true, "alert_id": uuid, "contacts_notified": number, "sms_queued": boolean }

import { guard, RATE_POLICIES } from '../_shared/rate_guard.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export interface TrustedContact {
  name: string;
  phone: string;
}

export interface RideRow {
  id: string;
  user_id: string;
  contacts: TrustedContact[];
}

export interface AlertRow {
  id: string;
  user_id: string;
  request_id: string;
  lat: number;
  lng: number;
  note: string | null;
  contacts_notified: boolean;
}

export interface SosDeps {
  loadRide: (rideId: string) => Promise<RideRow | null>;
  createAlert: (input: Omit<AlertRow, 'id'>) => Promise<AlertRow>;
  notifyAdmins: (alert: AlertRow) => Promise<number>;
  /** Placeholder transport: returns false when nothing was really sent. */
  sendMessage: (phone: string, body: string) => Promise<boolean>;
  now?: () => Date;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

function isCoordinate(value: unknown, min: number, max: number): value is number {
  return typeof value === 'number' && Number.isFinite(value) && value >= min && value <= max;
}

export function sosMessage(name: string, rideId: string): string {
  return `تنبيه طوارئ من توصّلني: ${name} طلب مساعدة أثناء الرحلة ${rideId}. حاول التواصل معه الآن.`;
}

export async function handleTriggerSos(req: Request, deps: SosDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let payload: { ride_id?: unknown; lat?: unknown; lng?: unknown; note?: unknown };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const rideId = typeof payload.ride_id === 'string' ? payload.ride_id.trim() : '';
  if (rideId === '') return json({ error: 'ride_id_required' }, 422);
  if (!isCoordinate(payload.lat, -90, 90)) return json({ error: 'invalid_lat' }, 422);
  if (!isCoordinate(payload.lng, -180, 180)) return json({ error: 'invalid_lng' }, 422);

  let ride: RideRow | null;
  try {
    ride = await deps.loadRide(rideId);
  } catch (error) {
    console.error('trigger-sos load failed', error);
    return json({ error: 'server_error' }, 500);
  }
  if (!ride) return json({ error: 'ride_not_found' }, 404);

  let alert: AlertRow;
  try {
    alert = await deps.createAlert({
      user_id: ride.user_id,
      request_id: rideId,
      lat: payload.lat,
      lng: payload.lng,
      note: typeof payload.note === 'string' ? payload.note.slice(0, 500) : null,
      contacts_notified: false,
    });
  } catch (error) {
    console.error('trigger-sos alert insert failed', error);
    return json({ error: 'server_error' }, 500);
  }

  let queued = 0;
  for (const contact of ride.contacts) {
    try {
      const sent = await deps.sendMessage(contact.phone, sosMessage(contact.name, rideId));
      if (sent) queued += 1;
    } catch (error) {
      // One bad number must not stop the other contacts or the alert row.
      console.error('sos delivery failed', contact.phone, error);
    }
  }

  let adminsNotified = 0;
  try {
    adminsNotified = await deps.notifyAdmins(alert);
  } catch (error) {
    console.error('admin notification failed', error);
  }

  return json({
    ok: true,
    alert_id: alert.id,
    contacts_notified: ride.contacts.length,
    sms_queued: queued > 0,
    admins_notified: adminsNotified,
    delivery: queued > 0 ? 'placeholder_sent' : 'placeholder_only',
  }, 201);
}

export function createDefaultDeps(): SosDeps {
  const client = async () => {
    const { createClient } = await import('https://esm.sh/@supabase/supabase-js@2');
    return createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    );
  };

  return {
    // Two queries on purpose: there is no FK between `requests` and
    // `user_safety_settings` (both point at `users`), so a PostgREST embed such
    // as `user_safety_settings(...)` cannot be resolved and the request fails
    // with a 500 before the 404 branch is ever reached.
    async loadRide(rideId: string): Promise<RideRow | null> {
      const supabase = await client();
      const { data, error } = await supabase
        .from('requests')
        .select('id, rider_id')
        .eq('id', rideId)
        .maybeSingle();
      if (error) throw error;
      if (!data) return null;

      const { data: settings, error: settingsError } = await supabase
        .from('user_safety_settings')
        .select('emergency_contacts')
        .eq('user_id', data.rider_id as string)
        .maybeSingle();
      if (settingsError) throw settingsError;

      const contacts = (settings?.emergency_contacts as TrustedContact[] | null) ?? [];
      return { id: data.id as string, user_id: data.rider_id as string, contacts };
    },
    async createAlert(input: Omit<AlertRow, 'id'>): Promise<AlertRow> {
      const supabase = await client();
      const { data, error } = await supabase
        .from('emergency_alerts')
        .insert({ ...input, kind: 'sos', status: 'open' })
        .select()
        .single();
      if (error) throw error;
      return data as AlertRow;
    },
    async notifyAdmins(alert: AlertRow): Promise<number> {
      const supabase = await client();
      const { data, error } = await supabase
        .from('users')
        .select('id')
        .eq('role', 'admin');
      if (error) throw error;
      const admins = (data ?? []) as { id: string }[];
      if (admins.length === 0) return 0;
      await supabase.from('notifications').insert(
        admins.map((admin) => ({
          user_id: admin.id,
          title: 'تنبيه SOS',
          body: `طلب مساعدة على الرحلة ${alert.request_id}`,
          payload: { alert_id: alert.id, request_id: alert.request_id },
        })),
      );
      return admins.length;
    },
    sendMessage(_phone: string, _body: string): Promise<boolean> {
      // PLACEHOLDER — no provider is called. Replace this one function with the
      // real SMS/WhatsApp client when the account exists (DEBT-007).
      // The number and the body are NOT logged: they are personal data and Edge
      // Function logs are retained by the platform.
      console.log('sos placeholder: no provider configured, message not sent (DEBT-007)');
      return Promise.resolve(false);
    },
  };
}

if (import.meta.main) {
  Deno.serve(async (req: Request) => {
    // F5: one SOS a minute per IP; the button is a hold-to-confirm, so a second
    // call inside the minute is a retry, not a new emergency.
    const blocked = await guard(req, RATE_POLICIES['trigger-sos']);
    return blocked ?? handleTriggerSos(req, createDefaultDeps());
  });
}
