-- Rider required documents: selfie + national ID (front & back) for gender verification.
-- Shared docs (selfie, national_id) are counted once per account across roles.
insert into public.role_required_documents (role, doc_kind, side, required, sort_order) values
  ('rider', 'selfie',      'single', true, 1),
  ('rider', 'national_id', 'front',  true, 2),
  ('rider', 'national_id', 'back',   true, 3)
on conflict (role, doc_kind, side) do update set required = excluded.required, sort_order = excluded.sort_order;
