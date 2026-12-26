-- ═══════════════════════════════════════════════════════════════════════════
-- The food safety declaration, as a row the matrix can show
-- ═══════════════════════════════════════════════════════════════════════════
-- The cook's matrix had an ID and a certificate and no declaration. The
-- declaration itself is not new: `kitchen_application_declarations` has stored
-- the version, the words and the moment of acceptance since 20270217, and
-- `kitchen_declaration_text(version)` is the single place those words live.
-- What was missing is the row that makes it a thing the matrix asks for, and
-- therefore a thing the form has to present.
--
-- `alter type ... add value` cannot be used in the same transaction that stores
-- the value, so apply this file on its own, statement by statement, the way
-- 20270109/20270110 and 20270218 already are.
--
-- Unnumbered on purpose: the publish agent's allocator owns the number.
-- ═══════════════════════════════════════════════════════════════════════════

alter type public.doc_kind add value if not exists 'food_safety_declaration';

-- This row cannot be written with `on conflict (role, doc_kind, side)`:
-- production has no unique constraint on those three columns. Its only unique
-- index on this table is `role_required_documents_key`, on the five-column
-- expression (role, COALESCE(vehicle_class,''), COALESCE(kitchen_type,''),
-- doc_kind, side), and an expression index cannot be named by ON CONFLICT.
-- The same insert shape was tried in a rolled-back transaction on 2026-12-26
-- and refused with "there is no unique or exclusion constraint matching the
-- ON CONFLICT specification". So the row is updated when it is there and
-- inserted when it is not, against the same three columns with both optional
-- ones empty — which is the row that index keys as '' / ''.
update public.role_required_documents
   set required = true,
       sort_order = 4
 where role = 'cook'
   and doc_kind = 'food_safety_declaration'
   and side = 'single'
   and coalesce(vehicle_class, '') = ''
   and coalesce(kitchen_type, '') = '';

insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
select 'cook', 'food_safety_declaration', 'single', true, 4
 where not exists (
   select 1
     from public.role_required_documents
    where role = 'cook'
      and doc_kind = 'food_safety_declaration'
      and side = 'single'
      and coalesce(vehicle_class, '') = ''
      and coalesce(kitchen_type, '') = ''
 );
