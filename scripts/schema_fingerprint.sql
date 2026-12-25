-- ═══════════════════════════════════════════════════════════════════════════
-- scripts/schema_fingerprint.sql — the shape of the database, as one list
-- ═══════════════════════════════════════════════════════════════════════════
-- A fresh replay is only worth running if its result can be compared with the
-- database that is actually serving customers. `pg_dump` needs a direct
-- connection; this produces the same information as sorted text over any client,
-- including the Management API, so the comparison works from CI and from a
-- laptop alike.
--
-- One row per object, each a single canonical line, ordered. Anything that
-- differs between two databases shows up as a line that is present in one list
-- and not the other — including a column, a default, an index, a policy, a
-- grant, a trigger, or the body of a function.
-- ═══════════════════════════════════════════════════════════════════════════

-- Extension-owned objects are excluded on purpose. 775 of production's 1,006
-- public functions and every PostGIS view, column and index belong to an
-- extension, and the replay installs a different PostGIS build than the one
-- running in production: comparing them makes the check red on every push for
-- something nobody on this project controls. A gate whose red is mostly the
-- platform is a gate everyone learns to ignore, which is worse than no gate.
-- The exclusion is stated here, in one place, and the check prints the count it
-- excluded so the number can never quietly grow.
with ext_obj as (
  select d.classid::regclass::text as class, d.objid
  from pg_depend d
  join pg_extension e on e.oid = d.refobjid
  where d.deptype = 'e'
),
ext_rel as (
  select d.objid as relid
  from pg_depend d
  join pg_extension e on e.oid = d.refobjid
  where d.deptype = 'e' and d.classid = 'pg_class'::regclass
),
objects as (
  -- columns, with their type, nullability and default
  select 'column' as kind,
         format('%s.%s.%s :: %s%s%s',
                c.table_name, '', c.column_name,
                c.data_type,
                case when c.is_nullable = 'NO' then ' not null' else '' end,
                coalesce(' default ' || c.column_default, '')) as def
  from information_schema.columns c
  where c.table_schema = 'public'
    and not exists (
      select 1 from ext_rel x
      join pg_class rc on rc.oid = x.relid
      where rc.relname = c.table_name
    )

  union all

  -- indexes, with the predicate that makes them partial
  select 'index',
         format('%s.%s :: %s', tablename, indexname, indexdef)
  from pg_indexes
  where schemaname = 'public'
    and not exists (
      select 1 from ext_rel x
      join pg_class rc on rc.oid = x.relid
      where rc.relname = pg_indexes.indexname
    )

  union all

  -- constraints: primary keys, uniques, foreign keys and checks
  select 'constraint',
         format('%s.%s :: %s %s',
                rel.relname, con.conname, con.contype,
                pg_get_constraintdef(con.oid, true))
  from pg_constraint con
  join pg_class rel on rel.oid = con.conrelid
  join pg_namespace n on n.oid = rel.relnamespace
  where n.nspname = 'public'
    and not exists (select 1 from ext_rel x where x.relid = rel.oid)

  union all

  -- triggers
  select 'trigger',
         format('%s.%s :: %s', rel.relname, tg.tgname, pg_get_triggerdef(tg.oid, true))
  from pg_trigger tg
  join pg_class rel on rel.oid = tg.tgrelid
  join pg_namespace n on n.oid = rel.relnamespace
  where n.nspname = 'public' and not tg.tgisinternal
    and not exists (select 1 from ext_rel x where x.relid = rel.oid)

  union all

  -- row level security, and the policies themselves
  select 'rls',
         format('%s :: %s', rel.relname, case when rel.relrowsecurity then 'enabled' else 'disabled' end)
  from pg_class rel
  join pg_namespace n on n.oid = rel.relnamespace
  where n.nspname = 'public' and rel.relkind = 'r'
    and not exists (select 1 from ext_rel x where x.relid = rel.oid)

  union all

  select 'policy',
         format('%s.%s :: %s %s %s %s',
                pol.tablename, pol.policyname, pol.cmd,
                coalesce(pol.qual, ''), coalesce(pol.with_check, ''), pol.permissive)
  from pg_policies pol
  where pol.schemaname = 'public'
    and not exists (
      select 1 from ext_rel x
      join pg_class rc on rc.oid = x.relid
      where rc.relname = pol.tablename
    )

  union all

  -- views, with their definition and the invoker option that decides whether a
  -- customer reads the view's owner's rows or their own
  select 'view',
         format('%s :: invoker=%s :: %s',
                c.relname,
                coalesce(array_to_string(c.reloptions, ','), ''),
                pg_get_viewdef(c.oid, true))
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('v', 'm')
    and not exists (select 1 from ext_rel x where x.relid = c.oid)

  union all

  -- functions, with the body a replay must reproduce, compared by what the
  -- body DOES rather than how it was typed.
  --
  -- This used to hash pg_get_functiondef verbatim, and that made the whole
  -- comparison lie: the same function pasted through the Supabase SQL editor
  -- comes back with different indentation and a different comment wrap, so 39
  -- functions read as "diverged" on 2026-12-25 when a semantic comparison found
  -- two real differences. A gate whose red is mostly formatting is a gate
  -- everybody learns to ignore.
  --
  -- So the body is normalised before hashing: whitespace collapsed, and lines
  -- that are only a comment dropped. What remains is the statements, in order.
  -- A real change to a function still changes the hash; a re-indent does not.
  select 'function',
         format('%s(%s) :: %s',
                p.proname,
                pg_get_function_identity_arguments(p.oid),
                md5(
                  regexp_replace(
                    regexp_replace(
                      p.prosrc,
                      '(?m)^[[:space:]]*--.*$', '', 'g'
                    ),
                    '[[:space:]]+', ' ', 'g'
                  )
                ))
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    -- Aggregates and window functions have no body to compare, and an extension's
    -- own functions are the platform's business, not this repository's record.
    and p.prokind in ('f', 'p')
    and not exists (
      select 1 from pg_depend d
      where d.objid = p.oid and d.deptype = 'e'
    )

  union all

  -- table grants, so a replay cannot quietly hand a customer write access
  select 'grant',
         format('%s :: %s :: %s', c.relname, pg_get_userbyid(a.grantee), a.privilege_type)
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  cross join lateral aclexplode(c.relacl) a
  where n.nspname = 'public'
    and c.relkind in ('r', 'v', 'm')
    and not exists (select 1 from ext_rel x where x.relid = c.oid)
    -- An object with no explicit ACL has no row here; coalescing it to an empty
    -- array is what produced "ACL arrays must be one-dimensional".
    and c.relacl is not null
  union all

  -- The exclusion, as a line the check prints and never compares (it starts
  -- with '#'). If this number grows, an extension was added or an extension
  -- grew, and the fingerprint quietly stopped describing part of the database.
  select '#excluded',
         format('%s extension-owned objects not compared', count(*))
  from ext_obj
)
select kind, def from objects
-- Sorted by hash, not by the text: two databases with different collations sort
-- the same strings differently, and a diff of two differently-ordered lists says
-- everything moved when nothing did.
order by kind, md5(def);
