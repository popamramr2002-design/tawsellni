-- Phase 12 Part G — G5: `offers` was never in the realtime publication.
--
-- `RiderOrdersRepository.watchOffers` already subscribes with
-- `.from('offers').stream(...)`, and `OffersScreen` renders that stream. A table
-- that is not in `supabase_realtime` accepts the subscription and then stays
-- silent forever, so the rider only saw an offer after a manual pull — the
-- root cause Part F measured (`offers` absent from the 8 published tables).
--
-- `REPLICA IDENTITY FULL` is set because the screen filters on `request_id`
-- (`.eq('request_id', …)`): without the full old-row image, an update or delete
-- that moves a row out of the filter is delivered without the columns the
-- filter needs, and the client keeps a stale offer.

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'offers'
  ) then
    alter publication supabase_realtime add table public.offers;
  end if;

  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relname = 'offers' and c.relreplident <> 'f'
  ) then
    alter table public.offers replica identity full;
  end if;
end $$;
