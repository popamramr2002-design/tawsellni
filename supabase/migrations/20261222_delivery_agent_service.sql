-- Add «مندوب توصيل» as a first-class service in the catalogue so it appears
-- in the admin Services page and as a card on the rider Home grid.
-- The app opens `/delivery-agent` for code `delivery_agent`.

update public.services
set sort_order = sort_order + 1, updated_at = now()
where code in ('ship', 'grocery', 'school') and sort_order >= 2;

insert into public.services (
  code, name_ar, name_en, icon, description, category,
  provider_type, requester_type, pricing_model,
  requires_tracking, requires_approval, color_theme, sort_order, active, image_position
) values (
  'delivery_agent', 'مندوب توصيل', 'Delivery agent', 'delivery_dining',
  'توصيل طرد أو مستند داخل المدينة عبر مندوب توصيل',
  'logistics', 'captain', 'rider', 'distance',
  true, false, '#0F766E', 2, true, 'background'
)
on conflict (code) do nothing;
