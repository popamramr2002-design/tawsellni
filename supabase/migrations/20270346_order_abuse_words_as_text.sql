-- 20270346_order_abuse_words_as_text.sql
--
-- The abusive-word list was a JSON array, and the panel's settings screen edits
-- JSON arrays as raw text — `["كلب","حمار"]`, with quotes and brackets — on a
-- phone. He edits his own settings from his phone, so the list he is supposed to
-- keep current has to be a line of words he can read and change, not JSON.
--
-- So the row becomes a plain string of words separated by a comma, an Arabic
-- comma or a new line, and the matching function splits it. An empty row flags
-- nothing, which is the only safe reading of "no words": a list nobody filled in
-- must never mark every order.

update public.app_settings
   set value = to_jsonb(array_to_string(
         case
           when jsonb_typeof(value) = 'array'
             then array(select jsonb_array_elements_text(value))
           else array[]::text[]
         end, ',')),
       value_type = 'string',
       description_ar = 'الكلمات اللي بتعلّم كلام العميل على الطلب إنه مسيئ، مفصولة بفاصلة. سيبها فاضية ومفيش حاجة هتتعلّم.'
 where key = 'order_abuse_words';

-- The match reads that string now, and one word is one word: a blank row marks
-- nothing, and a word with spaces around it is trimmed before it is compared.
create or replace function public.abusive_order_ids(
  p_kind text,
  p_ids uuid[]
) returns uuid[]
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  with words as (
    select lower(btrim(word)) as word
      from public.app_settings s,
           regexp_split_to_table(coalesce(s.value #>> '{}', ''), '\s*[,،\n]\s*') as word
     where s.key = 'order_abuse_words'
       and btrim(word) <> ''
  ),
  texts as (
    select r.id, lower(coalesce(r.notes, '')) as body
      from public.requests r
     where p_kind = 'ride' and r.id = any(p_ids)
    union all
    select s.id, lower(coalesce(s.notes, '')) as body
      from public.shipments s
     where p_kind = 'shipment' and s.id = any(p_ids)
    union all
    select k.id, lower(coalesce(k.notes, '')) as body
      from public.kitchen_orders k
     where p_kind = 'kitchen' and k.id = any(p_ids)
    union all
    select g.id, lower(coalesce(g.notes, '')) as body
      from public.grocery_orders g
     where p_kind = 'grocery' and g.id = any(p_ids)
  )
  select coalesce(array_agg(distinct t.id), '{}'::uuid[])
    from texts t
   where exists (select 1 from words w where t.body like '%' || w.word || '%');
$$;

comment on function public.abusive_order_ids(text, uuid[]) is
  'Which of these orders carry abusive words in the customer''s own notes, read from the panel''s order_abuse_words line. One call per page, so the list marks them without opening each order.';
