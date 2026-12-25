-- ── The shop's two papers ──────────────────────────────────────────────────
-- His words: سجل تجاري and بطاقة ضريبية are the merchant's documents, and
-- «الالتزام هيحدده الادمن من شاشة الادمن» — which of them is required and which
-- is optional is a row in the panel, not a rule in the app.
--
-- So: the kind has to exist in `doc_kind` before a row can name it, and the two
-- rows go into `role_required_documents` for `merchant` with the `required` flag
-- the panel flips. Nothing here is read by name anywhere in the app: the matrix
-- reads the table, so the operator adding a third paper to تاجر needs no build.

do $$
begin
  alter type public.doc_kind add value if not exists 'tax_card';
exception
  when duplicate_object then null;
end $$;

comment on type public.doc_kind is
  'A paper a person uploads. tax_card = بطاقة ضريبية, the merchant''s second paper next to commercial_license.';

-- Both start required: he named them as the shop''s documents. The operator
-- turns either off from /documents/roles, and the app follows that row.
insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
select 'merchant'::public.user_role, 'commercial_license'::public.doc_kind, 'single'::public.doc_side, true, 1
where not exists (
  select 1 from public.role_required_documents r
   where r.role = 'merchant'::public.user_role
     and r.doc_kind = 'commercial_license'::public.doc_kind
     and r.side = 'single'::public.doc_side
);

insert into public.role_required_documents (role, doc_kind, side, required, sort_order)
select 'merchant'::public.user_role, 'tax_card'::public.doc_kind, 'single'::public.doc_side, true, 2
where not exists (
  select 1 from public.role_required_documents r
   where r.role = 'merchant'::public.user_role
     and r.doc_kind = 'tax_card'::public.doc_kind
     and r.side = 'single'::public.doc_side
);

-- The property the screen depends on: a merchant row exists for both papers, and
-- each carries its own flag so the panel can change it.
do $$
declare
  v_rows int;
begin
  select count(*) into v_rows
    from public.role_required_documents
   where role = 'merchant'::public.user_role
     and doc_kind in ('commercial_license'::public.doc_kind, 'tax_card'::public.doc_kind);
  if v_rows <> 2 then
    raise exception 'merchant papers: expected 2 rows, found %', v_rows;
  end if;
end $$;
