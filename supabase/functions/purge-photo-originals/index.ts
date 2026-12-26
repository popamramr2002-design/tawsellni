// Supabase Edge Function: purge-photo-originals
//
// Deletes the private originals whose retention has run out. The public copy is
// untouched: it is what customers see and it never expires.
//
// Why a function and not plain SQL: the file has to go through the Storage API.
// Deleting the row from `storage.objects` in SQL would drop the metadata and
// leave the bytes in the bucket, which is the opposite of the point.
//
// Called by pg_cron through `public.request_photo_original_purge()`, which reads
// the hook URL from `app_settings.photo_original_purge_hook_url` and the shared
// secret from `admin_push_secrets.PHOTO_PURGE_SECRET` — the same two-table shape
// the push hook uses.
//
// Deploy:  supabase functions deploy purge-photo-originals
// Secrets: PHOTO_PURGE_SECRET (SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are
//          injected by the platform.)
// JWT:     verify_jwt = false in supabase/config.toml — the caller is a database
//          job, which authenticates with the shared secret instead.
//
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const BUCKET = 'kitchen-originals';
const BATCH = 200;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

/** Constant-time compare, so the secret cannot be guessed a character at a time. */
function secretMatches(provided: string | null, expected: string): boolean {
  if (!expected || !provided || provided.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i += 1) diff |= provided.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

type DueRow = { id: string; original_path: string };

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const expected = Deno.env.get('PHOTO_PURGE_SECRET') ?? '';
  if (!secretMatches(req.headers.get('x-purge-secret'), expected)) {
    return json({ error: 'unauthorized' }, 401);
  }

  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) return json({ error: 'not_configured' }, 500);

  const sb = createClient(url, key, { auth: { persistSession: false } });

  const { data, error } = await sb.rpc('photo_originals_due_for_purge', { p_limit: BATCH });
  if (error) return json({ error: 'due_query_failed', detail: error.message }, 500);

  const due = (data ?? []) as DueRow[];
  if (due.length === 0) return json({ purged: 0, failed: 0 });

  // One Storage call for the batch. A path that is already gone is not an error.
  const paths = due.map((row) => row.original_path);
  const { error: removeError } = await sb.storage.from(BUCKET).remove(paths);
  if (removeError) {
    // Nothing is marked: the rows stay due and the next run tries again.
    return json({ error: 'remove_failed', detail: removeError.message, attempted: paths.length }, 500);
  }

  const ids = due.map((row) => row.id);
  const { data: marked, error: markError } = await sb.rpc('mark_photo_originals_purged', { p_ids: ids });
  if (markError) {
    return json({ error: 'mark_failed', detail: markError.message, removed: paths.length }, 500);
  }

  return json({ purged: marked ?? ids.length, failed: 0 });
});
