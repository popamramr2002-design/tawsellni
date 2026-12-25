-- ═══════════════════════════════════════════════════════════════════════════
-- 20270217_kitchen_soups_section.sql — شوربات, the eleventh category
-- ═══════════════════════════════════════════════════════════════════════════
-- He asked for it by name, and the list is the admin's (20270214): adding a
-- category is one row, and the cook's picker and the customer's chips both read
-- it with no deploy.
--
-- Sorted between «خضار مطبوخة» and «سمك» — soup is served before the main dish in
-- the order a person reads a menu, not appended at the end because it arrived
-- last.
--
-- Verification: parsed with libpg_query and terminated. No database is touched.
-- ═══════════════════════════════════════════════════════════════════════════

insert into public.dish_sections (name, sort_order)
values ('شوربات', 55)
on conflict (name) do nothing;
