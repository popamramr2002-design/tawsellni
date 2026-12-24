-- 20270170_captain_gender.sql
--
-- A female rider can ask for a female captain. Two stored facts are needed
-- before any matching can be written, and neither exists today:
--
--   1. the captain's own gender, recorded when he or she registers, editable
--      in the panel, and read by whatever query decides who a ride is offered
--      to. It is a fact the person states about themselves. It is never
--      inferred from a name, a photo or a voice: a wrong guess here puts a
--      woman in a car she did not ask for.
--
--   2. the rider's preference on the request, nullable and off by default, so
--      every request placed without it behaves exactly as it does today.
--
-- The preference filters who the ride is *offered* to. It is not a suggestion:
-- a request marked this way must never quietly fall back to any captain,
-- because a setting that decays after a few minutes is worse than no setting.
-- What happens when no female captain is available is the owner's decision and
-- is deliberately not encoded here.

alter table public.captain_profiles
  add column if not exists gender text;

alter table public.captain_profiles
  drop constraint if exists captain_profiles_gender_check;
alter table public.captain_profiles
  add constraint captain_profiles_gender_check
  check (gender is null or gender in ('female', 'male'));

comment on column public.captain_profiles.gender is
  'What the captain states about themselves at registration: female or male. Null means not answered. Never inferred from a name.';

alter table public.requests
  add column if not exists wants_female_captain boolean not null default false;

comment on column public.requests.wants_female_captain is
  'The rider asked for a female captain. Filters who the ride is offered to; must never silently fall back to any captain.';

create index if not exists captain_profiles_gender_idx
  on public.captain_profiles (gender)
  where gender is not null;
