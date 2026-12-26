-- Capture of the role_required_documents rows for the classes «دينا» (dyna) and
-- «تريلا» (trailer), taken before they were deleted on 25 Dec 2026.
--
-- They were unreachable: the app selects role, doc_kind, side, required and
-- sort_order from this table and never reads vehicle_class
-- (lib/features/docs/data/documents_repository.dart:89,199), the panel does not
-- read the table, and neither class exists in vehicle_types. He asked for the
-- two classes gone from what anyone can choose; nothing was choosing them.
--
-- Re-run this file to restore them exactly. Ids are preserved on purpose.

insert into public.role_required_documents (id, role, doc_kind, side, required, sort_order, vehicle_class, enforced_from, kitchen_type)
values
  ('8ddab71c-8131-4513-9126-b272e7af88c5', 'captain', 'selfie', 'single', true, 7, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('61bec45a-c93f-4ab7-a74a-605373297392', 'captain', 'national_id', 'front', true, 5, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('d6ebe5f3-3814-4e0c-afa8-93734e14fdde', 'captain', 'national_id', 'back', true, 6, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('48011a22-9b01-4610-9bb8-86864bcaeb29', 'captain', 'police_record', 'single', true, 22, 'dyna', null, null),
  ('28afa875-706d-407e-8849-da78d9f8d032', 'captain', 'driving_license', 'front', true, 3, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('dfa26b91-5a5c-4c31-a5da-7a186230a79c', 'captain', 'driving_license', 'back', true, 4, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('834c312a-5de6-4a45-b6a9-7ff5a4616c50', 'captain', 'vehicle_license', 'front', true, 1, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('5b849243-f9ec-429a-a1ef-3a743eeef54e', 'captain', 'vehicle_license', 'back', true, 2, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('9df6f8cc-420d-4ab3-b245-927b11a51128', 'captain', 'vehicle_photo', 'single', true, 8, 'dyna', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('6a68be27-dc60-4bce-9f4b-5685fad21a5f', 'captain', 'commercial_license', 'single', true, 20, 'dyna', null, null),
  ('870c5c05-9f2e-49bc-b5e1-6147f2eab7bc', 'captain', 'license_grade', 'single', true, 21, 'dyna', null, null),
  ('65520613-46ff-435d-be5a-a72f48c19869', 'captain', 'selfie', 'single', true, 7, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('f46fe8f6-657b-4ab7-b5b5-9813acffa982', 'captain', 'national_id', 'front', true, 5, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('e1c24e8b-3fdd-41c1-b1d0-9ab3332c0e6f', 'captain', 'national_id', 'back', true, 6, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('d41bdbea-b397-41e4-9862-9c474cab8a7e', 'captain', 'police_record', 'single', true, 22, 'trailer', null, null),
  ('bd64868f-83c6-4b59-8235-2618cbc3a3c2', 'captain', 'driving_license', 'front', true, 3, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('eed8ea8a-408f-44bc-94b8-b07596fb4583', 'captain', 'driving_license', 'back', true, 4, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('4e5c8916-f8de-4916-9318-dbfc9f93112b', 'captain', 'vehicle_license', 'front', true, 1, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('f9f28b06-605c-4d3f-b637-2fc34349c75e', 'captain', 'vehicle_license', 'back', true, 2, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('09642166-7c83-441c-9ca0-75faac082831', 'captain', 'vehicle_photo', 'single', true, 8, 'trailer', '2027-01-07T22:00:00.000Z'::timestamptz, null),
  ('cdaef34e-0fc3-4eac-8e87-2cca353589d4', 'captain', 'commercial_license', 'single', true, 20, 'trailer', null, null),
  ('962a5d50-adaa-4089-9c3f-3c78cb77f322', 'captain', 'license_grade', 'single', true, 21, 'trailer', null, null)
on conflict (id) do nothing;
