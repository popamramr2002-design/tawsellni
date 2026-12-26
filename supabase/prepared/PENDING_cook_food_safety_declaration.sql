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

insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
values ('cook', 'food_safety_declaration', 'single', true, 4)
on conflict (role, doc_kind, side) do update
  set required = excluded.required,
      sort_order = excluded.sort_order;
