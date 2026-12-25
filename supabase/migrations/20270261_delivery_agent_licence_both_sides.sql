-- 20270261_delivery_agent_licence_both_sides.sql
--
-- He said «اكيد لازم الرخصة امامى وخلفى», and for the delivery agent production
-- seeds the front only, and optional: `driving_license | front | required = f`.
-- So a مندوب opens the documents screen and sees one side of a two-sided paper,
-- and nothing asks him for the other one. That is the gap he is looking at.
--
-- The captain already has both sides — front and back for `driving_license` and
-- for `vehicle_license`, in every vehicle class — so nothing is added for him
-- here. This file is only the delivery agent's licence.
--
-- NOT a dedupe. See the message that goes with this commit: the table's unique
-- index is `(role, COALESCE(vehicle_class,''), doc_kind, side)`, so the ten
-- captain rows per paper are ten vehicle classes, not ten copies. Collapsing
-- them would put the commercial register and the licence grade on a bus
-- captain, whose rows mark them optional today.

begin;

-- 1. The front becomes required.
update public.role_required_documents
   set required = true
 where role = 'delivery_agent'
   and doc_kind = 'driving_license'
   and side = 'front'
   and required is not true;

-- 2. The back is added, right after the front.
insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
select 'delivery_agent'::public.user_role,
       'driving_license'::public.doc_kind,
       'back'::public.doc_side,
       true,
       coalesce((select sort_order from public.role_required_documents
                  where role = 'delivery_agent' and doc_kind = 'driving_license'
                    and side = 'front' limit 1), 4)
where not exists (
  select 1 from public.role_required_documents
   where role = 'delivery_agent' and doc_kind = 'driving_license' and side = 'back'
);

commit;
