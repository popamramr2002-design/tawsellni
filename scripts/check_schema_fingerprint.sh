#!/usr/bin/env bash
# Compare a fresh replay fingerprint with production's, and fail only when the
# difference grows beyond the baseline in supabase/schema_fingerprint.baseline.txt.
#
# A check that is red for a known reason every run teaches everyone to ignore
# red. The baseline names every known difference with its reason, so red means
# "something new diverged" and nothing else.
#
# usage: check_schema_fingerprint.sh <fresh-fingerprint> <diff-output-path>
set -uo pipefail

fresh="${1:?fresh fingerprint path}"
report="${2:?diff output path}"
expected=supabase/schema_fingerprint.expected.txt
baseline=supabase/schema_fingerprint.baseline.txt

if [[ ! -f "$expected" ]]; then
  echo "::notice::no $expected yet - nothing to compare"
  exit 0
fi

diff -u "$expected" "$fresh" > "$report" || true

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
  select kind, count(*) as n, md5(string_agg(sig, '|' order by sig)) as digest
  from (
    select 'table' as kind, table_name as sig from information_schema.tables where table_schema='public'
    union all
    select 'column', table_name||'.'||column_name||':'||data_type from information_schema.columns where table_schema='public'
    union all
    select 'function', p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public'
    union all
    select 'trigger', tgname from pg_trigger where not tgisinternal
    union all
    select 'policy', schemaname||'.'||tablename||'.'||policyname from pg_policies where schemaname='public'
    union all
    select 'index', indexname from pg_indexes where schemaname='public'
  ) x group by kind order by kind;"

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
