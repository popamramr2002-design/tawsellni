// Supabase Edge Function: validate-pin
//
// The rider sets a 4-digit PIN on the request; the captain must enter it before
// the trip starts. Brute force is stopped by the database, not by memory: after
// three wrong PINs the ride is locked for 60 seconds (`requests` columns
// ride_pin_attempts / ride_pin_locked_until, migration 0031), so a restart of
// this function cannot reset the counter.
//
// Deploy: supabase functions deploy validate-pin
// Body:   { "ride_id": uuid, "pin": "1234" }
// Reply:  { "valid": boolean, "locked": boolean, "locked_until": string|null }

import { guard, RATE_POLICIES } from '../_shared/rate_guard.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

/** Wrong PINs allowed inside one window. */
export const MAX_ATTEMPTS = 3;

/** How long the ride stays locked after the last allowed attempt. */
export const LOCK_SECONDS = 60;

export interface PinState {
  attempts: number;
  lockedUntil: string | null;
}

export interface PinDecision extends PinState {
  valid: boolean;
  locked: boolean;
  reason: 'match' | 'mismatch' | 'locked';
}

export interface RidePinRow {
  id: string;
  ride_pin: string | null;
  ride_pin_attempts: number;
  ride_pin_locked_until: string | null;
}

export interface ValidatePinDeps {
  loadRide: (rideId: string) => Promise<RidePinRow | null>;
  savePinState: (rideId: string, state: PinState) => Promise<void>;
  now?: () => Date;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

/**
 * Pure decision: given the stored row, the submitted PIN and the clock, decide
 * the answer and the state to persist. Kept separate so every branch is testable
 * without a database.
 */
export function evaluatePin(input: {
  expected: string | null;
  provided: string;
  state: PinState;
  now: Date;
}): PinDecision {
  const lockedUntilMs = input.state.lockedUntil ? Date.parse(input.state.lockedUntil) : 0;
  const locked = Number.isFinite(lockedUntilMs) && lockedUntilMs > input.now.getTime();
  if (locked) {
    return {
      valid: false,
      locked: true,
      attempts: input.state.attempts,
      lockedUntil: input.state.lockedUntil,
      reason: 'locked',
    };
  }

  if (input.expected !== null && input.expected !== '' && input.provided === input.expected) {
    return { valid: true, locked: false, attempts: 0, lockedUntil: null, reason: 'match' };
  }

  const attempts = input.state.attempts + 1;
  if (attempts >= MAX_ATTEMPTS) {
    return {
      valid: false,
      locked: true,
      attempts: 0,
      lockedUntil: new Date(input.now.getTime() + LOCK_SECONDS * 1000).toISOString(),
      reason: 'locked',
    };
  }
  return { valid: false, locked: false, attempts, lockedUntil: null, reason: 'mismatch' };
}

/** HTTP handler; the dependency list is injected so tests never touch Supabase. */
export async function handleValidatePin(req: Request, deps: ValidatePinDeps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  let payload: { ride_id?: unknown; pin?: unknown };
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const rideId = typeof payload.ride_id === 'string' ? payload.ride_id.trim() : '';
  const pin = typeof payload.pin === 'string' ? payload.pin.trim() : '';
  if (rideId === '') return json({ error: 'ride_id_required' }, 422);
  if (!/^\d{4}$/.test(pin)) return json({ error: 'pin_invalid' }, 422);

  let ride: RidePinRow | null;
  try {
    ride = await deps.loadRide(rideId);
  } catch (error) {
    console.error('validate-pin load failed', error);
    return json({ error: 'server_error' }, 500);
  }
  if (!ride) return json({ error: 'ride_not_found' }, 404);

  const decision = evaluatePin({
    expected: ride.ride_pin,
    provided: pin,
    state: { attempts: ride.ride_pin_attempts ?? 0, lockedUntil: ride.ride_pin_locked_until ?? null },
    now: (deps.now ?? (() => new Date()))(),
  });

  // Only a wrong PIN or a new lock changes the stored counters.
  try {
    if (decision.reason !== 'match') {
      await deps.savePinState(rideId, {
        attempts: decision.attempts,
        lockedUntil: decision.lockedUntil,
      });
    } else if ((ride.ride_pin_attempts ?? 0) !== 0) {
      await deps.savePinState(rideId, { attempts: 0, lockedUntil: null });
    }
  } catch (error) {
    console.error('validate-pin save failed', error);
    return json({ error: 'server_error' }, 500);
  }

  return json({
    valid: decision.valid,
    locked: decision.locked,
    locked_until: decision.lockedUntil,
    reason: decision.reason,
    attempts_left: decision.locked ? 0 : MAX_ATTEMPTS - decision.attempts,
  });
}

export function createDefaultDeps(): ValidatePinDeps {
  return {
    async loadRide(rideId: string): Promise<RidePinRow | null> {
      const { createClient } = await import('https://esm.sh/@supabase/supabase-js@2');
      const client = createClient(
        Deno.env.get('SUPABASE_URL')!,
        Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      );
      const { data, error } = await client
        .from('requests')
        .select('id, ride_pin, ride_pin_attempts, ride_pin_locked_until')
        .eq('id', rideId)
        .maybeSingle();
      if (error) throw error;
      return (data as RidePinRow | null) ?? null;
    },
    async savePinState(rideId: string, state: PinState): Promise<void> {
      const { createClient } = await import('https://esm.sh/@supabase/supabase-js@2');
      const client = createClient(
        Deno.env.get('SUPABASE_URL')!,
        Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      );
      const { error } = await client
        .from('requests')
        .update({ ride_pin_attempts: state.attempts, ride_pin_locked_until: state.lockedUntil })
        .eq('id', rideId);
      if (error) throw error;
    },
  };
}

if (import.meta.main) {
  Deno.serve(async (req: Request) => {
    // F5: 3 attempts a minute per IP, before any PIN comparison.
    const blocked = await guard(req, RATE_POLICIES['validate-pin']);
    return blocked ?? handleValidatePin(req, createDefaultDeps());
  });
}
