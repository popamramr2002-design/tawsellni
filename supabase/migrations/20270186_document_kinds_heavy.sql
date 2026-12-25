-- ═══════════════════════════════════════════════════════════════════════════
-- 20270186_document_kinds_heavy.sql — the two papers heavy vehicles carry
-- ═══════════════════════════════════════════════════════════════════════════
-- «سيارات النقل لها اوراق اخرى مثل رخصة مهنية او رخصة درجة ثانية او اولى»
-- — two kinds the enum did not have. Added alone, in their own file, because a
-- new enum value cannot be used in the transaction that creates it.
alter type public.doc_kind add value if not exists 'commercial_license';
alter type public.doc_kind add value if not exists 'license_grade';
