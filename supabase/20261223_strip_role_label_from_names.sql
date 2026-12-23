-- 20261223_strip_role_label_from_names.sql
--
-- NOT APPLIED. This file is a proposal: read section 1, then run section 2.
--
-- Some rows in `public.users` carry a role label welded onto the end of the
-- person's name — «عمرو عبد السميع راكب». The app renders `users.name` exactly
-- as stored, so the label shows up in the drawer header as if it were part of
-- the name. The drawer is not the defect and neither is the header: the value
-- in the column is.
--
-- The labels below are the app's own, from `roleLabel_<role>` in
-- `lib/l10n/app_ar.arb` — the only strings it ever puts on a role:
--
--   rider          راكب
--   captain        كابتن
--   artisan        صنايعي
--   guardian       ولي أمر
--   deliveryAgent  مندوب
--   cook           طباخة
--   admin          إدارة
--
-- Two things keep a real name safe:
--   * the label must be preceded by whitespace, and
--   * the label must be one of those exact strings, so «عبد الراكب» does not
--     match: the label is «راكب», not «الراكب».
-- A name that genuinely ends in one of these words («محمد راكب») would match,
-- which is why section 1 prints the proposed result before section 2 writes.

-- 0. A copy to restore from, if the list in section 1 surprises anyone.
create table if not exists public.users_name_backup_20261223 as
select id, name, now() as backed_up_at from public.users;

-- 1. DRY RUN — run only this first and read it.
select id,
       name as current_name,
       btrim(regexp_replace(btrim(name), ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$', '')) as proposed_name
  from public.users
 where btrim(name) ~ ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$'
 order by current_name;

-- 2. THE FIX — one trailing label, preceded by whitespace, removed once.
--    A name that would become empty or one character long is left alone.
update public.users
   set name = btrim(regexp_replace(btrim(name), ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$', ''))
 where btrim(name) ~ ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$'
   and length(btrim(regexp_replace(btrim(name), ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$', ''))) >= 2;

-- 3. Check it afterwards: this must return no rows.
-- select id, name from public.users
--  where btrim(name) ~ ' (راكب|كابتن|صنايعي|ولي أمر|مندوب|طباخة|إدارة)$';
