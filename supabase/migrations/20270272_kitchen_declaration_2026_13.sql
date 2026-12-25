-- ── The declaration, version 2026-13 ───────────────────────────────────────
-- His text, exactly as he corrected it — twice — and not to be tidied: three
-- changes from `2026-12` and no others.
--   1. the opening «مطبخ بيتي» becomes «مطبخي / مطعمي», so a restaurant reads
--      itself into the sentence and a home kitchen still does;
--   2. «مسؤولة» becomes «مسؤول/ة», both forms shown rather than one chosen;
--   3. «وبالتزم» becomes «والتزم».
-- The pair appears once on purpose: he wrote «مطبخى / مطعمى» and kept it where it
-- matters, with «مطبخي» as the generic word for the rest of the sentence.
--
-- `2026-12` stays intact and stays returned, because every row already accepted
-- carries the words that person actually agreed to. A new version is a new
-- sentence, not an edit to an old one — that is what
-- `unique (application_id, version)` on `kitchen_application_declarations`
-- exists for.
--
-- The words live in this function and nowhere else, so the sentence the screen
-- shows and the sentence stored on the row cannot drift apart.

create or replace function public.kitchen_declaration_text(p_version text)
returns text
language sql
immutable
as $$
  select case p_version
    when '2026-12' then
      'أقرّ إني بطبخ في مطبخ بيتي، وبالتزم بنظافة المكان والمواد، وبإني مسؤولة عن '
      'سلامة الأكل اللي بيخرج من مطبخي، وبإني هبلّغ عن أي حالة تسمم أو شكوى فورًا. '
      'وبوافق إن المنصة تقدر توقف مطبخي لو ثبت إن فيه خطر على العميل.'
    when '2026-13' then
      'أقرّ إني بطبخ في مطبخي / مطعمي، والتزم بنظافة المكان والمواد، وبإني مسؤول/ة عن '
      'سلامة الأكل اللي بيخرج من مطبخي، وبإني هبلّغ عن أي حالة تسمم أو شكوى فورًا. '
      'وبوافق إن المنصة تقدر توقف مطبخي لو ثبت إن فيه خطر على العميل.'
    else null
  end;
$$;

revoke all on function public.kitchen_declaration_text(text) from public, anon;
grant execute on function public.kitchen_declaration_text(text) to authenticated, anon;

comment on function public.kitchen_declaration_text(text) is
  'The food-safety declaration''s words, one branch per version. 2026-12 addresses the cook as feminine and says «مطبخ بيتي»; 2026-13 says «مطبخي / مطعمي», «مسؤول/ة» and «والتزم». Rows keep the version they accepted.';

-- ── The properties ────────────────────────────────────────────────────────
do $$
declare
  v_old text := public.kitchen_declaration_text('2026-12');
  v_new text := public.kitchen_declaration_text('2026-13');
  v_back text;
begin
  if v_old is null or v_new is null then
    raise exception 'declaration: a version is missing (2026-12 or 2026-13)';
  end if;
  if v_old not like '%مسؤولة%' then
    raise exception 'declaration: 2026-12 no longer reads as it was accepted';
  end if;
  if v_new not like '%مسؤول/ة%'
     or v_new not like '%مطبخي / مطعمي%'
     or v_new not like '%، والتزم %' then
    raise exception 'declaration: 2026-13 is missing one of his three edits';
  end if;
  -- Exactly three substrings separate the versions, and no more: undoing them
  -- has to give back the sentence people already agreed to, character for
  -- character. A fourth difference — a retyped word, a stray comma — fails here.
  v_back := replace(
    replace(
      replace(v_new, 'مسؤول/ة', 'مسؤولة'),
      'مطبخي / مطعمي', 'مطبخ بيتي'),
    'والتزم', 'وبالتزم');
  if v_back <> v_old then
    raise exception 'declaration: 2026-13 differs from 2026-12 by more than the three edits';
  end if;
end $$;
