-- 20270301_artisan_service_row.sql — صنايعي is a service, not only a role
--
-- The home screen he approved has six tiles and `artisan` had no row in
-- `services`, so the sixth could only be drawn as a gap. `artisan` already
-- exists in `user_role` and has screens in the app; this gives it the row the
-- tile reads.
--
-- The order is the approved one, written explicitly by code rather than by
-- shifting whatever happens to be there: ride 1, مندوب توصيل 2, شحن 3, أكل بيتي
-- 4, سوبر ماركت 5, صنايعي 6, school 7. School keeps its row and stays out of the
-- tiles; it is drawn as the card below them.
--
-- Re-running this file changes nothing: the insert is `on conflict do nothing`
-- and the renumber is a fixed map, not an increment.
--
-- The صنايعي screens still read DemoHandymanRepository, so this row makes the
-- tile a live button onto demo data. That is the state he asked to land.

insert into public.services (
  code, name_ar, name_en, icon, description,
  category, provider_type, requester_type, pricing_model,
  requires_tracking, requires_approval, color_theme, sort_order, active, image_position
)
values (
  'artisan',
  'صنايعي',
  'Handyman',
  'handyman',
  'سباك أو كهربائي أو نجار أو أي صنايعي، بيجيلك البيت وبيسعّر شغلانته قبل ما يبدأ',
  'home',
  'platform',
  'rider',
  'quote',
  false,
  false,
  '#7C4DFF',
  6,
  true,
  'background'
)
on conflict (code) do nothing;

update public.services
   set sort_order = case code
                      when 'ride'           then 1
                      when 'delivery_agent' then 2
                      when 'ship'           then 3
                      when 'kitchens'       then 4
                      when 'grocery'        then 5
                      when 'artisan'        then 6
                      when 'school'         then 7
                    end
 where code in ('ride','delivery_agent','ship','kitchens','grocery','artisan','school');
