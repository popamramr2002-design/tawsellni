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
