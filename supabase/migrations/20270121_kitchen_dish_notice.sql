-- ═══════════════════════════════════════════════════════════════════════════
-- 20270121_kitchen_dish_notice.sql — a published dish tells the admin
-- ═══════════════════════════════════════════════════════════════════════════
-- The owner's decision: a cook's dish goes live immediately, with no
-- pre-approval, and the admin is told about it so it can be reviewed after the
-- fact. «الاصناف تظهر للعميل ويظهر تنبية للادمن ان فى منتج جديد نزل لمراجعته
-- ويكون به كل البيانات واسم المطبخ وبيانات الاتصال».
--
-- So the notification has to be enough to act on without opening anything:
-- dish name, price, section, whether there is a photo, the kitchen's name, and
-- the cook's name and phone so the admin can ring her.
--
-- It uses `notify_user`, the same path every other in-app notice takes — the
-- one whose anon grant was closed in 20270112. The trigger runs as the function
-- owner, so it can still call it.
--
-- Three deliberate choices:
--   * AFTER INSERT only. A cook correcting a typo must not page anybody.
--   * The insert is never failed by the notice: the whole body is wrapped, a
--     failure becomes a WARNING, and the dish still publishes. A cook's menu
--     must not be rejected because a notification table was busy.
--   * One row per admin, addressed to that admin, so each can dismiss her own.
--
-- Idempotent: create or replace, drop trigger if exists, re-runnable.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.kitchen_dish_published_notice() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kitchen public.kitchens%rowtype;
  v_admin uuid;
  v_has_photo boolean := (new.photo_url is not null and btrim(new.photo_url) <> '');
  v_title text;
  v_body text;
begin
  begin
    select * into v_kitchen from public.kitchens where id = new.kitchen_id;
    if not found then
      return new;
    end if;

    v_title := 'صنف جديد للنشر: ' || coalesce(new.name, '');
    v_body := coalesce(v_kitchen.name, 'مطبخ') ||
              ' — ' || coalesce(new.name, '') ||
              ' — ' || coalesce(new.price::text, '?') || ' ج.م' ||
              ' — ' || coalesce(nullif(btrim(new.section), ''), 'بدون قسم') ||
              case when v_has_photo then ' — مع صورة' else ' — بدون صورة' end ||
              ' — للتواصل: ' || coalesce(v_kitchen.cook_name, '') ||
              ' ' || coalesce(v_kitchen.phone, '');

    for v_admin in
      select id from public.users where role = 'admin' order by created_at
    loop
      perform public.notify_user(
        v_admin,
        'kitchen_dish_published',
        v_title,
        v_body,
        jsonb_build_object(
          'dish_id', new.id,
          'dish_name', new.name,
          'price', new.price,
          'section', new.section,
          'available', new.available,
          'has_photo', v_has_photo,
          'photo_url', new.photo_url,
          'kitchen_id', new.kitchen_id,
          'kitchen_name', v_kitchen.name,
          'kitchen_area', v_kitchen.area,
          'cook_name', v_kitchen.cook_name,
          'cook_phone', v_kitchen.phone,
          'created_at', new.created_at
        )
      );
    end loop;
  exception when others then
    -- A notice must never cost a cook her dish.
    raise warning 'kitchen_dish_published_notice failed for dish %: %', new.id, sqlerrm;
  end;

  return new;
end $$;

revoke all on function public.kitchen_dish_published_notice() from public, anon, authenticated;

drop trigger if exists kitchen_dishes_notify_admin on public.kitchen_dishes;
create trigger kitchen_dishes_notify_admin
  after insert on public.kitchen_dishes
  for each row execute function public.kitchen_dish_published_notice();
