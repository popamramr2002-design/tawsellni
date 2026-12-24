-- 20270161: the two client halves of the delivery gate, and what they need.
--
-- Production has refused `advance_trip('delivered')` since 22 December unless
-- the trip carries a proof photo (`PROOF_REQUIRED`, 0073) and the rider's code
-- has passed `verify_delivery_code` in the last ten minutes
-- (`DELIVERY_CODE_NOT_VERIFIED`, 0075). Neither half was ever built in the
-- client: `completeTrip` went straight to `advance_trip`, and the rider's
-- tracking screen showed only the ride-start PIN while the notification told
-- her «كود التسليم ظهر في شاشة التتبع». The same commit that lands this file
-- adds both halves.
--
-- What the client needs from the database, and what this file gives it:
--   1. a private bucket for the photo, `<uid>/<trip>-<ts>.<ext>`, which is the
--      one path shape `attach_trip_proof` accepts;
--   2. read access for the trip's rider and captain, so the photo is evidence
--      and not just a row;
--   3. `rider_delivery_code(request)`: the rider's own four digits, answered
--      to her and to nobody else.
--
-- The bucket already exists in production (probed 2026-12-24: an image upload
-- is refused by RLS, while a made-up bucket name answers NoSuchBucket), so
-- every statement here is written to run on top of it and to leave anything it
-- already has alone. Running this file twice changes nothing the second time.
--
-- Two things this file reads already exist in production and are created by no
-- migration in this record: `trips.proof_photo_url`, which the read policy below
-- and `attach_trip_proof` both name, and `delivery_codes`, which
-- `rider_delivery_code` reads. Section 0 creates both with `if not exists`, so on
-- production it changes nothing and on a replay it is the difference between
-- applying this file and failing on a column that does not exist.

-- ---------- 0. what production has and this record does not ----------
-- `trips.proof_photo_url` is read by the policy below and written by
-- `attach_trip_proof`. Production has the column; no migration here creates it,
-- so a replay refuses the policy with `column t.proof_photo_url does not exist`.
-- `if not exists` makes this the missing piece on a replay and a no-op on
-- production.
alter table public.trips add column if not exists proof_photo_url text;

-- `delivery_codes` is the same story: production has the table, the record does
-- not (the fingerprint baseline lists its columns, constraints, grants and
-- policy). The shape below is production's, taken from
-- `schema_fingerprint.expected.txt`, so a replay builds the table the function
-- reads instead of the function naming a table that is not there.
create table if not exists public.delivery_codes (
  request_id uuid primary key,
  code text not null,
  attempts integer not null default 0,
  locked_until timestamptz,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  constraint delivery_codes_code_check check (code ~ '^[0-9]{4}$'),
  constraint delivery_codes_attempts_check check (attempts >= 0 and attempts <= 10),
  constraint delivery_codes_request_id_fkey foreign key (request_id)
    references public.requests(id) on delete cascade
);

-- ---------- 1. the bucket ----------
-- Private: the photo is evidence for one trip, not a public asset. Five
-- megabytes and images only, the same limits `shipment-proofs` carries.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('trip-proofs', 'trip-proofs', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

-- ---------- 2. who may write and read a trip proof ----------
-- The uploader writes only inside their own `<uid>/` folder, which is the same
-- rule `attach_trip_proof` enforces before it records the path: the bucket and
-- the function have to agree, or a photo can be uploaded and then refused.
drop policy if exists "trip proof upload own folder" on storage.objects;
create policy "trip proof upload own folder" on storage.objects for insert to authenticated
with check (
  bucket_id = 'trip-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- The captain reads back what he uploaded; the rider reads the photo of her own
-- trip; an admin reads anything. The rider is matched through `trips`, because
-- that is where `attach_trip_proof` records the path.
drop policy if exists "trip proof read rider captain admin" on storage.objects;
create policy "trip proof read rider captain admin" on storage.objects for select to authenticated
using (
  bucket_id = 'trip-proofs'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or is_admin()
    or exists (
      select 1 from public.trips t
      join public.requests r on r.id = t.request_id
      where r.rider_id = auth.uid()
        and t.proof_photo_url = name
    )
    or exists (
      select 1 from public.trips t
      where t.captain_id = auth.uid()
        and t.proof_photo_url = name
    )
  )
);

-- A captain may replace or withdraw his own upload before the trip closes; he
-- cannot touch another captain's folder.
drop policy if exists "trip proof delete own folder" on storage.objects;
create policy "trip proof delete own folder" on storage.objects for delete to authenticated
using (
  bucket_id = 'trip-proofs'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- ---------- 3. the rider's four digits ----------
-- `verify_delivery_code` answers the captain. This answers the rider, because
-- she is the one who has to say the digits out loud at the door and until now
-- had no screen that showed them.
--
-- Every refusal is the same empty object on purpose: a caller who is not the
-- rider learns nothing, and cannot tell "no such request" from "not yours" from
-- "no code yet". Only `auth.uid()` is trusted; there is no admin path and no
-- parameter that widens it.
create or replace function public.rider_delivery_code(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_rider uuid;
  v_code text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false);
  end if;

  select r.rider_id into v_rider
  from public.requests r
  where r.id = p_request_id;

  if v_rider is null or v_rider <> v_uid then
    return jsonb_build_object('ok', false);
  end if;

  select c.code into v_code
  from public.delivery_codes c
  where c.request_id = p_request_id;

  if v_code is null or btrim(v_code) = '' then
    return jsonb_build_object('ok', false);
  end if;

  return jsonb_build_object('ok', true, 'code', v_code);
end;
$$;

comment on function public.rider_delivery_code(uuid) is
  'رمز التسليم لصاحب الطلب فقط. أي متصل آخر يحصل على إجابة فارغة، بلا تمييز بين طلب غير موجود وطلب ليس له.';

revoke all on function public.rider_delivery_code(uuid) from public;
revoke all on function public.rider_delivery_code(uuid) from anon;
grant execute on function public.rider_delivery_code(uuid) to authenticated;
