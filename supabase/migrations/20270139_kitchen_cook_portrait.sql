-- ═══════════════════════════════════════════════════════════════════════════
-- 20270139_kitchen_cook_portrait.sql — her face, where the cover sits
-- ═══════════════════════════════════════════════════════════════════════════
-- The kitchen page opens with a photograph of food. The owner wants the cook's
-- own face there instead: a woman cooking for her neighbours is the reason
-- anyone orders, and a plate of ملوخية cannot carry that. The column is the only
-- new data; the view gains it so a customer can see her face.
--
-- Nothing else about the view changes. It still carries the area and never a
-- street, a coordinate or a phone number: `kitchen_pickup` holds the address and
-- still has no customer policy, so this view cannot reach it even by mistake.
--
-- `create or replace view` cannot add a column, so the view is dropped and
-- recreated. Its `security_invoker` option and its SELECT-only grant are
-- restated here, in the same file, so the recreate cannot quietly widen what a
-- customer may do with it — 20270130 removed the write grants on purpose.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.kitchens
  add column if not exists cook_portrait_url text;

comment on column public.kitchens.cook_portrait_url is
  'The cook''s own photograph, shown where the cover sits on her page. Public: it is her face, not her address.';

drop view if exists public.kitchen_cards;

create view public.kitchen_cards
with (security_invoker = true) as
select
  k.id,
  k.name,
  k.area,
  k.city,
  k.description,
  k.cover_url,
  k.cook_portrait_url,
  k.photo_urls,
  k.is_open,
  k.min_order,
  k.delivery_fee,
  k.service_fee,
  k.prep_minutes,
  k.sort_order,
  k.created_at
from public.kitchens k
where k.status = 'active';

-- Same posture as 20270130: read only, and nothing for the public role.
--
-- A recreated view inherits the schema's default ACL, so it comes back holding
-- more than the view it replaced: the first apply of this file gave anon
-- `rxtm` (SELECT, REFERENCES, TRIGGER, MAINTAIN) where 20270130 had left `rm`.
-- Revoking only the write privileges would have left the rest in place, so the
-- revoke is `all` and the single grant puts SELECT back. Verified after apply:
-- anon and authenticated hold `r` and nothing else.
revoke all on public.kitchen_cards from public;
revoke all on public.kitchen_cards from anon, authenticated;
grant select on public.kitchen_cards to anon, authenticated;
