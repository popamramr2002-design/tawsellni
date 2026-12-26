-- ═══════════════════════════════════════════════════════════════════════════
-- The cook's health certificate is required — and still not the door
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270218 seeded it as `required = false`, reading «not a gate» as «not asked
-- for». They are two different things. A certificate is a legal condition for
-- handling other people's food in Egypt (two years' validity), and a row the
-- matrix never demands is a row nobody uploads.
--
-- What this does NOT do: stop the application. The cook submits name, phone,
-- address, pin, photos and dishes without it. What waits for it is
-- `role_docs_complete('cook')` — the kitchen going live, not the form.
--
-- Unnumbered on purpose: the publish agent's allocator owns the number.
-- ═══════════════════════════════════════════════════════════════════════════

update public.role_required_documents
   set required = true
 where role = 'cook'
   and doc_kind = 'health_certificate'
   and side = 'single';
