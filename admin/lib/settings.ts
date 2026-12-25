'use client';

import { getSupabase } from './supabase';
import { NOT_WRITTEN, wrote } from './write';

/**
 * Every Step 11 page reads and writes through the browser client with the public
 * anon key. Writes are allowed by the admin RLS policies (`is_admin()`), which is
 * why no service-role key is bundled — that key must never reach the browser.
 */
export function requireClient() {
  const sb = getSupabase();
  if (!sb) {
    throw new Error(
      'لم يتم ضبط اتصال Supabase. أضف NEXT_PUBLIC_SUPABASE_URL و NEXT_PUBLIC_SUPABASE_ANON_KEY في .env.local ثم أعد التشغيل.',
    );
  }
  return sb;
}

/** Reads one `app_settings` row; a missing row or table returns the fallback. */
export async function readSetting<T>(key: string, fallback: T): Promise<T> {
  const sb = getSupabase();
  if (!sb) return fallback;
  const { data, error } = await sb.from('app_settings').select('value').eq('key', key).maybeSingle();
  if (error || !data) return fallback;
  return (data.value ?? fallback) as T;
}

/** Upserts one `app_settings` row and stamps who saved it. */
export async function writeSetting(key: string, value: unknown): Promise<void> {
  const sb = requireClient();
  const { data: auth } = await sb.auth.getUser();
  const { data: written, error } = await sb
    .from('app_settings')
    .upsert(
      {
        key,
        value: value as Record<string, unknown>,
        updated_at: new Date().toISOString(),
        updated_by: auth.user?.id ?? null,
      },
      { onConflict: 'key' },
    )
    .select('key');
  if (error) throw new Error(`تعذّر حفظ «${key}»: ${error.message}`);
  if (!wrote(written)) throw new Error(`تعذّر حفظ «${key}»: ${NOT_WRITTEN}`);
}

/** Writes typed columns (font, tier colours, payment mirrors) on the `theme` row. */
export async function updateSettingsRow(
  key: string,
  patch: Record<string, unknown>,
): Promise<void> {
  const sb = requireClient();
  const { data: existing } = await sb.from('app_settings').select('key').eq('key', key).maybeSingle();
  if (!existing) {
    const { data: written, error } = await sb
      .from('app_settings')
      .insert({ key, value: {}, ...patch })
      .select('key');
    if (error) throw new Error(error.message);
    if (!wrote(written)) throw new Error(NOT_WRITTEN);
    return;
  }
  const { data: written, error } = await sb
    .from('app_settings')
    .update(patch)
    .eq('key', key)
    .select('key');
  if (error) throw new Error(error.message);
  if (!wrote(written)) throw new Error(NOT_WRITTEN);
}
