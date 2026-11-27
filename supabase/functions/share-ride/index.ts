// Supabase Edge Function: share-ride
//
// Creates a per-share token for a live ride, appends it to `requests.shared_with`
// and builds the public tracking link. Delivery (WhatsApp/SMS) is a PLACEHOLDER:
// the payload is logged, never sent (tech_debt.md DEBT-007).
//
// Deploy: supabase functions deploy share-ride
// Body:   { "ride_id": uuid, "contact_phone": "01xxxxxxxxx" }
// Reply:  { "ok": true, "token": uuid, "link": string, "delivery": "placeholder" }

import { guard, RATE_POLICIES } from '../_shared/rate_guard.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export const DEFAULT_BASE_URL = 'https://tawsellni.app';

/** Rides keep at most this many share tokens. */
export const MAX_SHARE_TOKENS = 10;

export interface ShareRideRow {
  id: string;
  shared_with: string[];
}

export interface ShareRideDeps {
  loadRide: (rideId: string) => Promise<ShareRideRow | null>;
  saveShare: (rideId: string, tokens: string[]) => Promise<void>;
  sendMessage: (phone: string, body: string) => Promise<boolean>;
  baseUrl?: string;
  newToken?: () => string;
  now?: () => Date;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

/** Egyptian mobile: 11 digits starting 01, optionally prefixed with +20/20. */
export function normaliseEgyptianPhone(raw: string): string | null {
  let digits = raw.replace(/[^\d]/g, '');
  if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.length === 12 && digits.startsWith('20')) return `0${digits.slice(2)}`;
  if (digits.length === 11 && digits.startsWith('01')) return digits;
  return null;
}

export function shareLink(rideId: string, token: string, baseUrl = DEFAULT_BASE_URL): string {
  const base = baseUrl.replace(/\/+$/, '');
  return `${base}/track/${rideId}?t=${token}`;
}

export function shareMessage(link: string): string {
  return `تابع رحلتي على توصّلني مباشرة من هذا الرابط: ${link}`;
}

export async function handleShareRide(req: Request, deps: ShareRideDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let payload: { ride_id?: unknown; contact_phone?: unknown };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const rideId = typeof payload.ride_id === 'string' ? payload.ride_id.trim() : '';
  const rawPhone = typeof payload.contact_phone === 'string' ? payload.contact_phone : '';
  if (rideId === '') return json({ error: 'ride_id_required' }, 422);

  const phone = normaliseEgyptianPhone(rawPhone);
  if (!phone) return json({ error: 'invalid_phone' }, 422);

  let ride: ShareRideRow | null;
  try {
    ride = await deps.loadRide(rideId);
  } catch (error) {
    console.error('share-ride load failed', error);
    return json({ error: 'server_error' }, 500);
  }
  if (!ride) return json({ error: 'ride_not_found' }, 404);

  const existing = Array.isArray(ride.shared_with) ? ride.shared_with : [];
  if (existing.length >= MAX_SHARE_TOKENS) {
    return json({ error: 'share_limit_reached', limit: MAX_SHARE_TOKENS }, 429);
  }

  const token = (deps.newToken ?? (() => crypto.randomUUID()))();
  const tokens = [...existing.filter((value) => value !== token), token];
  try {
    await deps.saveShare(rideId, tokens);
  } catch (error) {
    console.error('share-ride save failed', error);
    return json({ error: 'server_error' }, 500);
  }

  const link = shareLink(rideId, token, deps.baseUrl);
  let delivered = false;
  try {
    delivered = await deps.sendMessage(phone, shareMessage(link));
  } catch (error) {
    console.error('share delivery failed', error);
  }

  return json(
    {
      ok: true,
      token,
      link,
      shared_count: tokens.length,
      delivery: delivered ? 'placeholder_sent' : 'placeholder_only',
    },
    201,
  );
}

export function createDefaultDeps(): ShareRideDeps {
  const client = async () => {
    const { createClient } = await import('https://esm.sh/@supabase/supabase-js@2');
    return createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    );
  };

  return {
    async loadRide(rideId: string): Promise<ShareRideRow | null> {
      const supabase = await client();
      const { data, error } = await supabase
        .from('requests')
        .select('id, shared_with')
        .eq('id', rideId)
        .maybeSingle();
      if (error) throw error;
      return (data as ShareRideRow | null) ?? null;
    },
    async saveShare(rideId: string, tokens: string[]): Promise<void> {
      const supabase = await client();
      const { error } = await supabase
        .from('requests')
        .update({ shared_with: tokens })
        .eq('id', rideId);
      if (error) throw error;
    },
    sendMessage(_phone: string, _body: string): Promise<boolean> {
      // PLACEHOLDER — replace this single function when a provider exists.
      // The number and the body are NOT logged (personal data); only the fact
      // that nothing was sent.
      console.log('share placeholder: no provider configured, message not sent (DEBT-007)');
      return Promise.resolve(false);
    },
    baseUrl: Deno.env.get('PUBLIC_TRACK_BASE_URL') ?? DEFAULT_BASE_URL,
  };
}

if (import.meta.main) {
  Deno.serve(async (req: Request) => {
    // F5: 10 share links an hour per IP.
    const blocked = await guard(req, RATE_POLICIES['share-ride']);
    return blocked ?? handleShareRide(req, createDefaultDeps());
  });
}
