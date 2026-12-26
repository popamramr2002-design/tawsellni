#!/usr/bin/env bash
# Compare a fresh replay fingerprint with production's, and fail only when the
# difference grows beyond the baseline in supabase/schema_fingerprint.baseline.txt.
#
# A check that is red for a known reason every run teaches everyone to ignore
# red. The baseline names every known difference with its reason, so red means
# "something new diverged" and nothing else.
#
# usage: check_schema_fingerprint.sh <fresh-fingerprint> <diff-output-path> [<expected-fingerprint>]
#
# <expected-fingerprint> is what the replay is compared against. When the caller
# passes one, it is the database that is serving customers right now, read live
# by the workflow; the committed snapshot below is the fallback for a run with no
# production credentials. A snapshot of main compared with main is a mirror, not
# a check: it cannot see production drift at all.
set -uo pipefail

fresh="${1:?fresh fingerprint path}"
report="${2:?diff output path}"
expected="${3:-supabase/schema_fingerprint.expected.txt}"
if [[ ! -f "$expected" ]]; then
  echo "::error::the fingerprint to compare against does not exist: $expected"
  exit 1
fi
echo "comparing against: $expected"
baseline=supabase/schema_fingerprint.baseline.txt
changed_baseline=supabase/schema_fingerprint.changed.baseline.txt

if [[ ! -f "$expected" ]]; then
  echo "::notice::no $expected yet - nothing to compare"
  exit 0
fi

# Lines starting with '#' are the fingerprint's own header: what it excluded and
# why. They are not objects, they differ between any two Postgres builds, and
# they are printed rather than compared.
grep '^#' "$fresh" || true
tmp_expected="${report}.expected"
tmp_fresh="${report}.fresh"
grep -v '^#' "$expected" | grep -vx 'kind | def' > "$tmp_expected" || true
grep -v '^#' "$fresh" | grep -vx 'kind | def' > "$tmp_fresh" || true

diff -u "$tmp_expected" "$tmp_fresh" > "$report" || true

python3 - "$report" "$baseline" <<'PY'
import re
import sys

diff_path, baseline_path = sys.argv[1], sys.argv[2]
key_re = re.compile(r'^[+-]\s*([a-z_ ]+?)\s*\|\s*([^:]+?)\s*::')

now = set()
current = None
for line in open(diff_path, encoding='utf-8', errors='replace'):
    if not re.match(r'^[+-][^+-]', line):
        continue
    match = key_re.match(line)
    if match:
        current = (match.group(1).strip(), match.group(2).strip())
    if current:
        now.add(current)

known = set()
for line in open(baseline_path, encoding='utf-8'):
    if line.startswith('#') or not line.strip():
        continue
    head = line.split('  ## ')[0]
    if '|' not in head:
        continue
    kind, name = head.split('|', 1)
    # The baseline keeps each object's definition after ` :: `, while the diff
    # keys are cut at ` :: `. Comparing the full strings would make every
    # baselined object unmatchable, so an object that has just STOPPED differing
    # would be reported as a new difference - the report would say the opposite
    # of what happened. Cut both sides the same way.
    name = name.split(' :: ')[0]
    known.add((kind.strip(), name.strip()))

gone = sorted(known - now)
new = sorted(now - known)

if gone:
    print(f"{len(gone)} baselined difference(s) are gone - resolved:")
    for kind, name in gone[:20]:
        print(f"  resolved: {kind} | {name}")

if new:
    print("::error::the replay diverges from production in ways the baseline does not list")
    for kind, name in new[:40]:
        print(f"  NEW: {kind} | {name}")
    print(f"{len(new)} new difference(s); {len(now)} in total")
    sys.exit(1)

print(f"no new divergence: {len(now)} known difference(s) between the record and production")
PY
presence_rc=$?

# ---------------------------------------------------------------------------
# The second comparison: the same object, a different body.
#
# The presence check above keys on (kind, name) and throws away everything after
# the '::'. That made it structurally incapable of noticing a function whose
# body changed: the old line and the new line share a key, so the change can
# never appear as a new divergence. `advance_trip` disagreed with the record for
# a full day while this check was green.
#
# So every object present on both sides is compared by its whole line, and any
# difference is a divergence unless supabase/schema_fingerprint.changed.baseline.txt
# names it with a reason. That file starts empty on purpose.
# ---------------------------------------------------------------------------
python3 - "$tmp_expected" "$tmp_fresh" "$changed_baseline" <<'PY'
import sys

expected_path, fresh_path, changed_baseline = sys.argv[1], sys.argv[2], sys.argv[3]

def load(path):
    out = {}
    for line in open(path, encoding='utf-8', errors='replace'):
        line = line.rstrip('\n')
        if not line.strip():
            continue
        key = line.split(' :: ', 1)[0].strip()
        out[key] = line
    return out

expected = load(expected_path)
fresh = load(fresh_path)

changed = sorted(k for k in expected.keys() & fresh.keys() if expected[k] != fresh[k])

known = set()
try:
    for line in open(changed_baseline, encoding='utf-8'):
        if line.startswith('#') or not line.strip():
            continue
        head = line.split('  ## ')[0]
        if '|' in head:
            kind, name = head.split('|', 1)
            known.add(f"{kind.strip()} | {name.strip()}")
        else:
            known.add(head.strip())
except FileNotFoundError:
    pass

new = [k for k in changed if k not in known]

if new:
    print('::error::the replay produces a different definition for objects the record already has')
    for key in new[:40]:
        print(f'  CHANGED: {key}')
        print(f'    production: {expected[key].split(" :: ", 1)[-1][:160]}')
        print(f'    replay    : {fresh[key].split(" :: ", 1)[-1][:160]}')
    print(f'{len(new)} changed definition(s) the baseline does not list')
    sys.exit(1)

if changed:
    print(f'{len(changed)} known changed definition(s), all baselined')
else:
    print('no changed definitions: every object both databases share has the same body')
PY
changed_rc=$?

# ---------------------------------------------------------------------------
# The six-number digest.
#
# The comparison above is exact and unreadable: a divergence of one trigger and
# a divergence of a hundred look the same on screen. These six numbers are the
# same information small enough to read, and `supabase/schema_digest.production.txt`
# is production's own — a fixed point, never regenerated from the replay.
#
# Non-fatal for now: it prints SAME or DIFFERS per kind and always exits 0, so
# the first runs report rather than fail. Make a kind fatal only once its
# difference is understood.
# ---------------------------------------------------------------------------
digest_query="
  with ext_rel as (
    select d.objid as relid from pg_depend d join pg_extension e on e.oid = d.refobjid
    where d.deptype = 'e' and d.classid = 'pg_class'::regclass
  ),
  own as (
    select 'table' as kind, table_name as sig from information_schema.tables
     where table_schema='public'
       and not exists (select 1 from ext_rel x join pg_class rc on rc.oid=x.relid where rc.relname=information_schema.tables.table_name)
    union all
    select 'column', table_name||'.'||column_name||':'||data_type from information_schema.columns
     where table_schema='public'
       and not exists (select 1 from ext_rel x join pg_class rc on rc.oid=x.relid where rc.relname=information_schema.columns.table_name)
    union all
    select 'function', p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' from pg_proc p
     join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and not exists (select 1 from pg_depend d join pg_extension e on e.oid=d.refobjid where d.objid=p.oid and d.deptype='e')
    union all
    select 'trigger', tgname from pg_trigger tg
     where not tgisinternal
       and not exists (select 1 from ext_rel x where x.relid=tg.tgrelid)
    union all
    select 'policy', pol.schemaname||'.'||pol.tablename||'.'||pol.policyname from pg_policies pol
     where pol.schemaname='public'
       and not exists (select 1 from ext_rel x join pg_class rc on rc.oid=x.relid where rc.relname=pol.tablename)
    union all
    select 'index', i.indexname from pg_indexes i
     where i.schemaname='public'
       and not exists (select 1 from ext_rel x join pg_class rc on rc.oid=x.relid where rc.relname=i.indexname)
  )
  select kind, count(*) as n, md5(string_agg(sig, '|' order by sig)) as digest
  from own group by kind order by kind;"

if [[ -n "${DATABASE_URL:-}" ]] && command -v psql >/dev/null 2>&1; then
  replay_digest="$(psql "$DATABASE_URL" -At -F '  ' -c "$digest_query" 2>/dev/null || true)"
  if [[ -n "$replay_digest" ]]; then
    echo
    echo "schema digest — replay beside production"
    python3 - "$replay_digest" supabase/schema_digest.production.txt <<'PY'
import sys

replay = {}
for line in sys.argv[1].splitlines():
    parts = line.split()
    if len(parts) == 3:
        replay[parts[0]] = (parts[1], parts[2])

production = {}
for line in open(sys.argv[2], encoding='utf-8'):
    line = line.strip()
    if not line or line.startswith('#'):
        continue
    parts = line.split()
    if len(parts) == 3:
        production[parts[0]] = (parts[1], parts[2])

print(f"{'kind':10} {'production':>28} {'replay':>28}   verdict")
for kind in sorted(set(production) | set(replay)):
    p = production.get(kind)
    r = replay.get(kind)
    verdict = 'SAME' if p == r else 'DIFFERS'
    pn = f"{p[0]} {p[1][:12]}" if p else 'missing'
    rn = f"{r[0]} {r[1][:12]}" if r else 'missing'
    print(f"{kind:10} {pn:>28} {rn:>28}   {verdict}")
PY

    # Production's own triggers, by name, for whoever reads this next. The
    # replay's are already in the fingerprint above; the question this answers
    # is which triggers production has that the record may never have known.
    echo
    echo "production triggers, by name (from supabase/schema_digest.production.triggers.txt, when present):"
    if [[ -f supabase/schema_digest.production.triggers.txt ]]; then
      grep -v '^#' supabase/schema_digest.production.triggers.txt | sed '/^$/d' | sed 's/^/  /'
    else
      echo "  (not recorded yet)"
    fi
  fi
fi

# Each comparison above reports its own verdict; the script fails if either one
# did. Without this the first comparison's exit code is lost the moment a second
# command runs after it, and the step goes green over a printed ::error:: - which
# is how a gate becomes decoration.
if [ "${presence_rc:-0}" -ne 0 ] || [ "${changed_rc:-0}" -ne 0 ]; then
  echo "::error title=Schema divergence::the replay and production differ in a way the baselines do not explain; see the report above and the uploaded schema-diff.txt"
  exit 1
fi
exit 0
