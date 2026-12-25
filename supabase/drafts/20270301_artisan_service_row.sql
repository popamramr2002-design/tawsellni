-- ═══════════════════════════════════════════════════════════════════════════
-- 20270301_artisan_service_row.sql — صنايعي exists as a service, not only as a role
-- ═══════════════════════════════════════════════════════════════════════════
-- The home screen he approved has six tiles: شحن وطرود، مندوب توصيل، توصيل
-- الركاب / صنايعي، سوبر ماركت، أكل بيتي, with school as a card below. `artisan`
-- is a role in `user_role` and has screens in the app, but it has no row in
-- `services`, so the home screen can only draw five tiles and the sixth place in
-- the approved layout is empty.
--
-- This adds the row. It does not add a table behind it: the صنايعي screens read
-- `DemoHandymanRepository` (see `handyman_repository.dart`, which lists the five
-- tables a real backend would need). Applying this row makes the tile appear and
-- makes it a live button, so it goes in when those screens are ready to be
-- tapped, not before.
--
-- Sort order 4 puts it between توصيل الركاب (1) and سوبر ماركت, matching the
-- approved order; the existing rows are renumbered around it in one statement so
-- the gap does not depend on what their current values happen to be.
--
-- pricing_model is 'quote': nobody has set a price list for trades, and 'quote'
-- is the one value in the check constraint that says so honestly rather than
-- inventing a distance or a fixed number.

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
  4,
  true,
  'background'
)
on conflict (code) do nothing;

-- Keep the approved order: ride 1, artisan 4, and everything that was at 4 or
-- above moves down one so no two rows share a position.
update public.services set sort_order = sort_order + 1
 where code <> 'artisan' and sort_order >= 4;

-- The school card carries a subtitle in the approved design; the row already has
-- it («اشتراك شهري لنقل الطالب من البيت للمدرسة والعودة»), so nothing is written
-- here. Stated rather than assumed: if a future seed drops it, the card goes
-- blank and this comment is where to look.
