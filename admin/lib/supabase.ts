'use client';

import { createClient, type SupabaseClient } from '@supabase/supabase-js';

let client: SupabaseClient | null = null;

/**
 * The localStorage key this panel keeps its session under.
 *
 * The panel and the Flutter web app are served from the same origin
 * (github.io/.../tawsellni/admin and .../tawsellni/app), and both Supabase
 * clients default to the same key for the project ref, `sb-<ref>-auth-token`.
 * A driver signing in to the web app would then overwrite the admin session and
 * the panel would come up as a driver: logged out, and on retry "no admin
 * rights". An explicit key per app makes that impossible.
 */
export const ADMIN_AUTH_STORAGE_KEY = 'amhom-admin-auth';

/**
 * Browser Supabase client (public anon key only).
 * Admin privileges come from `public.users.role = 'admin'` + the RLS policies in
 * supabase/migrations/0002_rls.sql, never from a service-role key in the bundle.
 */
export function getSupabase(): SupabaseClient | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) return null;
  if (!client) {
    client = createClient(url, key, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
        storageKey: ADMIN_AUTH_STORAGE_KEY,
      },
    });
  }
  return client;
}

export const isConfigured = (): boolean =>
  Boolean(process.env.NEXT_PUBLIC_SUPABASE_URL && process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY);
