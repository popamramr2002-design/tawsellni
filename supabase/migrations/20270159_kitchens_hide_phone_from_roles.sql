-- 20270159_kitchens_hide_phone_from_roles.sql
-- The cook's phone number was readable by any signed-out visitor.
--
-- `kitchens` carries a SELECT policy for anon and authenticated with
-- `using (status = 'active')`, and a table-level SELECT grant. The public view
-- `kitchen_cards` deliberately leaves phone out — its fifteen columns contain no
-- phone — but a visitor holding the anon key can query the table itself and read
-- the column the view was written to hide.
--
-- This is a grant fix, NOT a policy fix, and the next reader should not
-- "simplify" it back into one: RLS decides which ROWS you may see and never
-- which COLUMNS, so no policy change can hide this column. Tightening the
-- policy instead would have taken the storefront down with the leak, because
-- kitchen_cards is security_invoker and therefore needs the caller to hold
-- SELECT on every column it reads. So the table-level
-- grant goes and a column list takes its place, covering exactly what the view
-- selects and nothing else. The phone stays readable to the operator, to the
-- cook through my_kitchens() (security definer), and to anything running as the
-- service role.
--
-- kitchen_cards is security_invoker, so it runs as the caller and needs SELECT
-- on the columns it reads. That is why the grant is narrowed rather than
-- dropped: dropping it would take the storefront down with the leak.

-- Both client roles lose it: a signed-in customer has no more business reading
-- her number than a stranger does, and the same column list serves both.
revoke select on public.kitchens from anon, authenticated;

grant select (
  id, application_id, name, cook_name, area, city, description, cover_url,
  photo_urls, status, is_open, min_order, delivery_fee, service_fee,
  prep_minutes, sort_order, created_at, updated_at, cook_portrait_url
) on public.kitchens to anon, authenticated;
