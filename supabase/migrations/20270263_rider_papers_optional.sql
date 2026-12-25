-- 20270263_rider_papers_optional.sql
--
-- «مستندات الراكب اختيارية الا لو عايز يطلب كابتن انثى» — a rider's papers are
-- optional, except for the one thing they gate: asking for a female captain.
--
-- So the seed flips the rider's three rows to optional. The gate itself does not
-- live here and cannot: `role_required_documents` says what a role must hold, and
-- this is a requirement on one capability inside a role. See the note at the end.

begin;

update public.role_required_documents
   set required = false
 where role = 'rider'
   and required is true;

commit;

-- What this table cannot say, recorded where the next person will look:
--
--   A paper can be optional for the role and required for one thing the role can
--   do. The rider's identity papers are exactly that: nothing needs them, and the
--   female-captain request does. `role_required_documents` has
--   (role, vehicle_class, doc_kind, side, required, sort_order) and no dimension
--   that names a capability, so the requirement has to be written in the feature
--   that needs it - a check in the female-captain request, with a sentence that
--   says why. When a third capability needs a fourth paper, the column to add is
--   `capability text` (null = the whole role), and this comment is the reason.
