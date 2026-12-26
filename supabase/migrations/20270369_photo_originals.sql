-- ═══════════════════════════════════════════════════════════════════════════
-- The original of every kitchen photo, kept private and intact.
--
-- A kitchen photo now lands in two places, and the row that owns it names both:
--
--   public copy   kitchen-photos (public)  — 1600 px longest edge, JPEG, no EXIF
--   original      kitchen-originals (private) — the bytes the phone produced,
--                 full resolution with its EXIF and its GPS position intact
--
-- The public copy is what a customer's screen reads, exactly as today. The
-- original is evidence: only an admin can open it, and its coordinates are
-- recorded on `photo_originals` so a reviewer can check the photo was taken at
-- the kitchen without parsing EXIF in the browser.
--
-- Nothing here is public: the bucket is private, there is no read policy for
-- anon or for a cook, and no public URL is ever built for it. The only way in is
-- a short-lived signed URL minted by an admin.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. The private bucket ──────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('kitchen-originals', 'kitchen-originals', false, 15728640,
        array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- No SELECT policy for anon or for a signed-in cook: a cook never reads back the
-- original, and without a read policy no public URL and no signed URL can exist
-- for anyone but an admin.

drop policy if exists "photo original upload anon" on storage.objects;
create policy "photo original upload anon" on storage.objects for insert
to anon
with check (
  bucket_id = 'kitchen-originals'
  -- The application form is open to a woman with no account yet, and the public
  -- bucket already lets her write under `applications/` only. The original
  -- follows the same path rule, so the two copies cannot drift apart.
  and (storage.foldername(name))[1] = 'applications'
);

drop policy if exists "photo original upload member" on storage.objects;
create policy "photo original upload member" on storage.objects for insert
to authenticated
with check (
  bucket_id = 'kitchen-originals'
  and (
    (storage.foldername(name))[1] = 'applications'
    -- Same membership test the public bucket uses for `kitchens/<id>/...`, so a
    -- cook can write her own kitchen's original and nobody else's.
    or (
      (storage.foldername(name))[1] = 'kitchens'
      and public.is_kitchen_member(((storage.foldername(name))[2])::uuid)
    )
  )
);

drop policy if exists "photo original admin read" on storage.objects;
create policy "photo original admin read" on storage.objects for select
to authenticated
using (bucket_id = 'kitchen-originals' and public.is_admin());

drop policy if exists "photo original admin delete" on storage.objects;
create policy "photo original admin delete" on storage.objects for delete
to authenticated
using (bucket_id = 'kitchen-originals' and public.is_admin());

-- Deliberately no UPDATE policy: an original is never overwritten in place.

-- ── 2. The row that names both copies ──────────────────────────────────────

create table if not exists public.photo_originals (
  id uuid primary key default gen_random_uuid(),
  -- The public copy this original belongs to. One original per public photo.
  public_url text not null unique,
  -- The object path inside `kitchen-originals` (never a URL).
  original_path text not null unique,
  bucket text not null default 'kitchen-originals',
  owner_kind text not null check (owner_kind in ('application', 'kitchen', 'dish')),
  owner_id uuid,
  -- Where the phone says the photo was taken, read from the original's EXIF
  -- before it was stored. Null when the photo carries no position.
  lat double precision check (lat is null or (lat between -90 and 90)),
  lon double precision check (lon is null or (lon between -180 and 180)),
  taken_at timestamptz,
  width integer,
  height integer,
  bytes bigint,
  uploaded_by uuid,
  -- When the original stops being kept. Null means "kept": the operator can set
  -- the retention to 0 to keep every original.
  expires_at timestamptz,
  -- Set when the file is gone. The row stays so the admin screen can say what
  -- happened instead of showing an error.
  purged_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_photo_originals_public_url
  on public.photo_originals (public_url);
create index if not exists idx_photo_originals_owner
  on public.photo_originals (owner_kind, owner_id);
create index if not exists idx_photo_originals_expiry
  on public.photo_originals (expires_at)
  where purged_at is null;

alter table public.photo_originals enable row level security;

drop policy if exists "admins read photo originals" on public.photo_originals;
create policy "admins read photo originals" on public.photo_originals for select
to authenticated
using (public.is_admin());

-- Nothing but the function below writes this table: a client that could insert
-- freely could point a public URL at an original that is not its own.
revoke insert, update, delete on public.photo_originals from anon, authenticated;

-- ── 3. The one write path ──────────────────────────────────────────────────

create or replace function public.record_photo_original(
  p_public_url text,
  p_original_path text,
  p_owner_kind text,
  p_owner_id uuid default null,
  p_lat double precision default null,
  p_lon double precision default null,
  p_taken_at timestamptz default null,
  p_width integer default null,
  p_height integer default null,
  p_bytes bigint default null
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_days integer;
begin
  -- The public copy must live in the public kitchen bucket; the original must be
  -- a plain object path in the private one. Both are checked here, not in the
  -- client, so a wrong or hostile caller cannot record a pointer to anything.
  if p_public_url is null
     or p_public_url !~ '^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/kitchen-photos/'
  then
    raise exception 'photo_original_bad_public_url' using errcode = '22023';
  end if;

  if p_original_path is null
     or not (
       p_original_path ~ '^applications/[A-Za-z0-9._-]+$'
       or p_original_path ~ '^kitchens/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/[A-Za-z0-9._-]+$'
     )
  then
    raise exception 'photo_original_bad_path' using errcode = '22023';
  end if;

  if p_owner_kind is null or p_owner_kind not in ('application', 'kitchen', 'dish') then
    raise exception 'photo_original_bad_owner' using errcode = '22023';
  end if;

  v_days := public.photo_original_retention_days();

  insert into public.photo_originals (
    public_url, original_path, owner_kind, owner_id,
    lat, lon, taken_at, width, height, bytes, uploaded_by, expires_at
  ) values (
    p_public_url, p_original_path, p_owner_kind, p_owner_id,
    p_lat, p_lon, p_taken_at, p_width, p_height, p_bytes, auth.uid(),
    case when v_days > 0 then now() + make_interval(days => v_days) else null end
  )
  on conflict (public_url) do update
    set original_path = excluded.original_path,
        owner_kind = excluded.owner_kind,
        owner_id = excluded.owner_id,
        lat = excluded.lat,
        lon = excluded.lon,
        taken_at = excluded.taken_at,
        width = excluded.width,
        height = excluded.height,
        bytes = excluded.bytes,
        expires_at = excluded.expires_at,
        purged_at = null
  returning id into v_id;

  return v_id;
end $$;

comment on function public.record_photo_original is
  'Records the private original behind a public kitchen photo, with the position the phone wrote in its EXIF. Called by the app right after both uploads.';

revoke all on function public.record_photo_original(
  text, text, text, uuid, double precision, double precision, timestamptz, integer, integer, bigint
) from public;
grant execute on function public.record_photo_original(
  text, text, text, uuid, double precision, double precision, timestamptz, integer, integer, bigint
) to anon, authenticated;
-- ═══════════════════════════════════════════════════════════════════════════
-- 4. How long an original is kept
--
-- The original exists so a reviewer can check a photo, not so the project pays
-- for it forever: the public copy is what the product serves. Ninety days is the
-- default, and the operator changes it from the dashboard — the number lives in
-- `app_settings`, never in the code. Setting it to 0 keeps every original.
-- ═══════════════════════════════════════════════════════════════════════════

insert into public.app_settings (key, value)
values ('photo_original_retention_days', '90'::jsonb)
on conflict (key) do nothing;

create or replace function public.photo_original_retention_days()
returns integer
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select case
              when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::integer
              when jsonb_typeof(value) = 'string' and btrim(value #>> '{}') <> ''
                then btrim(value #>> '{}')::numeric::integer
              else null
            end
       from public.app_settings
      where key = 'photo_original_retention_days'),
    90);
$$;

comment on function public.photo_original_retention_days() is
  'Days an original is kept, from app_settings (default 90, 0 = keep forever).';

create or replace function public.photo_originals_due_for_purge(p_limit integer default 200)
returns table (id uuid, original_path text)
language sql stable security definer set search_path = public as $$
  select o.id, o.original_path
    from public.photo_originals o
   where o.purged_at is null
     and o.expires_at is not null
     and o.expires_at <= now()
   order by o.expires_at
   limit greatest(1, least(coalesce(p_limit, 200), 1000));
$$;

create or replace function public.mark_photo_originals_purged(p_ids uuid[])
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_count integer;
begin
  update public.photo_originals
     set purged_at = now()
   where id = any(p_ids)
     and purged_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- The file itself has to go through the Storage API: a SQL delete from
-- `storage.objects` would drop the row and leave the bytes in the bucket. So the
-- purge is an Edge Function, called from cron the same way the push hook is.
revoke all on function public.photo_originals_due_for_purge(integer) from public, anon, authenticated;
revoke all on function public.mark_photo_originals_purged(uuid[]) from public, anon, authenticated;

create or replace function public.request_photo_original_purge()
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_url text;
  v_secret text;
begin
  select value #>> '{}' into v_url
    from public.app_settings where key = 'photo_original_purge_hook_url';
  if v_url is null or btrim(v_url) = '' then
    return;
  end if;
  select value into v_secret
    from public.admin_push_secrets where key = 'PHOTO_PURGE_SECRET';
  if v_secret is null or btrim(v_secret) = '' then
    return;
  end if;
  begin
    perform net.http_post(
      url := v_url,
      body := '{}'::jsonb,
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-purge-secret', v_secret
      )
    );
  exception when others then
    -- No pg_net, or the function is not deployed: nothing is marked, and the
    -- next run tries again. Nothing is ever recorded as purged that is not.
    null;
  end;
end $$;

revoke all on function public.request_photo_original_purge() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'purge-photo-originals',
      '30 3 * * *',
      'select public.request_photo_original_purge()'
    );
  end if;
end $$;

-- Rows written before the column existed start their clock at the upload.
update public.photo_originals
   set expires_at = created_at + make_interval(days => public.photo_original_retention_days())
 where expires_at is null
   and purged_at is null
   and public.photo_original_retention_days() > 0;
-- ═══════════════════════════════════════════════════════════════════════════
-- 5. The archive that has to exist before anything is deleted
--
-- A month's originals are deleted only after that month's archive has been
-- downloaded at least once, by a named admin, on a recorded date. The purge
-- skips every original whose month has no completed archive and tries again the
-- next day — so the worst case is storage that grows, never a photo that is gone
-- before its backup was taken.
-- ═══════════════════════════════════════════════════════════════════════════

create table if not exists public.photo_original_archives (
  -- The first day of the month the originals were uploaded in.
  month date primary key,
  downloaded_at timestamptz,
  downloaded_by uuid references public.users (id) on delete set null,
  files integer,
  bytes bigint,
  created_at timestamptz not null default now()
);

alter table public.photo_original_archives enable row level security;

drop policy if exists "admins read photo archives" on public.photo_original_archives;
create policy "admins read photo archives" on public.photo_original_archives for select
to authenticated
using (public.is_admin());

-- Written only by the function below, so the name and the date are the caller's
-- and cannot be forged by a client that merely has the anon key.
revoke insert, update, delete on public.photo_original_archives from anon, authenticated;

create or replace function public.photo_original_archive_months()
returns table (
  month date,
  files integer,
  bytes bigint,
  downloaded_at timestamptz,
  downloaded_by uuid
)
language sql stable security definer set search_path = public as $$
  select date_trunc('month', o.created_at)::date as month,
         count(*)::integer as files,
         coalesce(sum(o.bytes), 0)::bigint as bytes,
         a.downloaded_at,
         a.downloaded_by
    from public.photo_originals o
    left join public.photo_original_archives a
      on a.month = date_trunc('month', o.created_at)::date
   where public.is_admin()
   group by 1, a.downloaded_at, a.downloaded_by
   order by 1 desc;
$$;

create or replace function public.photo_original_archive_files(p_month date)
returns table (id uuid, original_path text, bytes bigint, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select o.id, o.original_path, o.bytes, o.created_at
    from public.photo_originals o
   where public.is_admin()
     and o.purged_at is null
     and date_trunc('month', o.created_at)::date = date_trunc('month', p_month)::date
   order by o.created_at, o.original_path;
$$;

create or replace function public.mark_photo_archive_downloaded(
  p_month date,
  p_files integer,
  p_bytes bigint
) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  insert into public.photo_original_archives (month, downloaded_at, downloaded_by, files, bytes)
  values (date_trunc('month', p_month)::date, now(), auth.uid(), p_files, p_bytes)
  on conflict (month) do update
    set downloaded_at = excluded.downloaded_at,
        downloaded_by = excluded.downloaded_by,
        files = excluded.files,
        bytes = excluded.bytes;
end $$;

revoke all on function public.mark_photo_archive_downloaded(date, integer, bigint)
  from public, anon;
grant execute on function public.mark_photo_archive_downloaded(date, integer, bigint)
  to authenticated;
revoke all on function public.photo_original_archive_months() from public, anon;
grant execute on function public.photo_original_archive_months() to authenticated;
revoke all on function public.photo_original_archive_files(date) from public, anon;
grant execute on function public.photo_original_archive_files(date) to authenticated;

-- The purge now refuses any month that has no completed archive.
create or replace function public.photo_originals_due_for_purge(p_limit integer default 200)
returns table (id uuid, original_path text)
language sql stable security definer set search_path = public as $$
  select o.id, o.original_path
    from public.photo_originals o
   where o.purged_at is null
     and o.expires_at is not null
     and o.expires_at <= now()
     -- The backup comes first. No archive for the month, no deletion — the row
     -- stays due and the next run looks again.
     and exists (
       select 1
         from public.photo_original_archives a
        where a.month = date_trunc('month', o.created_at)::date
          and a.downloaded_at is not null
     )
   order by o.expires_at
   limit greatest(1, least(coalesce(p_limit, 200), 1000));
$$;

revoke all on function public.photo_originals_due_for_purge(integer)
  from public, anon, authenticated;
