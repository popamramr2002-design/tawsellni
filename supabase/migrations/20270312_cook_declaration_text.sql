-- ═══════════════════════════════════════════════════════════════════════════
-- The declaration's words, version 2027-01
-- ═══════════════════════════════════════════════════════════════════════════
-- The 2026-12 text was one long sentence ending in «هبلّغ عن أي حالة تسمم أو
-- شكوى فورًا»: it never says who she reports to, and it is written about a home
-- kitchen in the feminine. The owner rewrote it as two concrete lines: three
-- named duties (the place, how it is cooked, how it is stored), and two things
-- she does if someone gets ill — tell the administration, and stop cooking.
--
-- Both versions stay in the function. A row accepted under 2026-12 keeps its own
-- text on the row, so nothing already agreed changes meaning retroactively.
--
-- Unnumbered on purpose: the publish agent's allocator owns the number.
-- ═══════════════════════════════════════════════════════════════════════════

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
    when '2027-01' then
      'أنا مسؤول عن نظافة المطبخ وطريقة تحضير الأكل وتخزينه، والأكل اللي بيخرج من مطبخي لازم يكون نظيف وآمن.'
      || E'\n\n' ||
      'ولو أي حد اشتكى إنه تعب بعد ما أكل من مطبخي، هبلّغ الإدارة فورًا وهوقف الشغل لحد ما الموضوع يبان.'
    else null
  end;
$$;

revoke all on function public.kitchen_declaration_text(text) from public, anon;
-- Production already carries this grant from the function's first creation on
-- 20270217; a fresh replay had none, which made the record disagree with the
-- database that serves customers. Stated here so a new database matches.
grant execute on function public.kitchen_declaration_text(text) to authenticated;
