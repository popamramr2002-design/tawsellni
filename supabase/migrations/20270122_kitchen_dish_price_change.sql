-- ═══════════════════════════════════════════════════════════════════════════
-- 20270122_kitchen_dish_price_change.sql — a price change after publication
-- ═══════════════════════════════════════════════════════════════════════════
-- 20270121 tells the admin when a dish is published. This one tells her when a
-- price moves afterwards, and only then.
--
-- The reasoning, because it decides what stays silent: a customer who saw 85
-- and is charged 120 is the only edit on that table that can actually harm
-- someone. A corrected name, a better description, a new section or a better
-- photograph are the typo fixes a cook must be able to make without paging
-- anybody, so the trigger fires on price alone — `when (new.price is distinct
-- from old.price)` — and the function checks it again in case the trigger is
-- ever recreated without its WHEN clause.
--
-- Same shape as the publish notice: one row per admin, everything needed to act
-- in the payload, the whole body wrapped so a notification failure becomes a
-- warning and never costs the cook her edit.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.kitchen_dish_price_changed_notice() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen public.kitchens%rowtype;
  v_admin uuid;
  v_title text;
  v_body text;
begin
  if new.price is not distinct from old.price then
    return new;
  end if;

  begin
    select * into v_kitchen from public.kitchens where id = new.kitchen_id;
    if not found then
      return new;
    end if;

    v_title := 'تغيير سعر: ' || coalesce(new.name, '');
    v_body := coalesce(v_kitchen.name, 'مطبخ') ||
              ' — ' || coalesce(new.name, '') ||
              ' — من ' || coalesce(old.price::text, '?') ||
              ' إلى ' || coalesce(new.price::text, '?') || ' ج.م' ||
              ' — للتواصل: ' || coalesce(v_kitchen.cook_name, '') ||
              ' ' || coalesce(v_kitchen.phone, '');

    for v_admin in
      select id from public.users where role = 'admin' order by created_at
    loop
      perform public.notify_user(
        v_admin,
        'kitchen_dish_price_changed',
        v_title,
        v_body,
        jsonb_build_object(
          'dish_id', new.id,
          'dish_name', new.name,
          'old_price', old.price,
          'new_price', new.price,
          'section', new.section,
          'available', new.available,
          'photo_url', new.photo_url,
          'kitchen_id', new.kitchen_id,
          'kitchen_name', v_kitchen.name,
          'kitchen_area', v_kitchen.area,
          'cook_name', v_kitchen.cook_name,
          'cook_phone', v_kitchen.phone,
          'changed_at', now()
        )
      );
    end loop;
  exception when others then
    -- A notice must never cost a cook her edit.
    raise warning 'kitchen_dish_price_changed_notice failed for dish %: %', new.id, sqlerrm;
  end;

  return new;
end $$;

revoke all on function public.kitchen_dish_price_changed_notice() from public, anon, authenticated;

drop trigger if exists kitchen_dishes_notify_price on public.kitchen_dishes;
create trigger kitchen_dishes_notify_price
  after update on public.kitchen_dishes
  for each row
  when (new.price is distinct from old.price)
  execute function public.kitchen_dish_price_changed_notice();
