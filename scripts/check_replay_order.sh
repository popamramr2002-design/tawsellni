#!/usr/bin/env bash
# scripts/check_replay_order.sh - every migration must be named in the order
#
# The replay runs the files supabase/replay_order.txt names, not everything in
# supabase/migrations/. That is deliberate - the numbers are history, not order -
# but it has a trap: a migration dropped into the directory that nobody adds to
# the order file is never run, and a green replay says nothing about it. Three
# files were in exactly that state on 2026-12-23 (20270157, 20270158, 20270159),
# and the first anyone knew was a production error.
#
# This is the one-line check that closes it: a file with no line in the order
# fails the job, and a line naming a file that does not exist fails too (a
# rename that forgot the order file, or a typo that dropped a file silently).
#
# Duplicate numbers are also checked here, without a database, because the
# expensive check in replay_migrations.sh needs a Postgres container and a
# twelve-minute round trip. On 2026-12-25 a merge brought four files that reused
# numbers the tree had already spent (20270252, 20270264, 20270265, 20270266);
# this catches that in a second. The baseline in
# supabase/duplicate_numbers_baseline.txt still tolerates the historical ones.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ORDER=supabase/replay_order.txt
if [[ ! -f "$ORDER" ]]; then
  echo "::error::$ORDER is missing, so the replay falls back to filename order"
  exit 1
fi

mapfile -t files < <(find supabase/migrations -maxdepth 1 -name '*.sql' -printf '%f\n' | sort)
# A file may be named plainly, or named with a leading "skip " when it is
# deliberately not replayed (the reason sits beside the line). Both count as
# named: what this check refuses is a file nobody mentioned at all.
mapfile -t named < <(grep -v '^[[:space:]]*#' "$ORDER" | grep -v '^[[:space:]]*$' | sed 's/[[:space:]]*$//' | sed 's/^skip //')

declare -A is_named=()
for n in "${named[@]}"; do is_named["$n"]=1; done
declare -A is_file=()
for f in "${files[@]}"; do is_file["$f"]=1; done

unnamed=()
for f in "${files[@]}"; do
  [[ -n "${is_named[$f]:-}" ]] || unnamed+=("$f")
done

ghost=()
for n in "${named[@]}"; do
  [[ -n "${is_file[$n]:-}" ]] || ghost+=("$n")
done

echo "migrations: ${#files[@]} files, ${#named[@]} named in $ORDER"

status=0
if (( ${#unnamed[@]} > 0 )); then
  echo "::error::${#unnamed[@]} migration(s) are in supabase/migrations but not named in $ORDER, so the replay never runs them"
  for f in "${unnamed[@]}"; do echo "  UNNAMED: $f"; done
  status=1
fi
if (( ${#ghost[@]} > 0 )); then
  echo "::error::${#ghost[@]} line(s) in $ORDER name a file that does not exist"
  for n in "${ghost[@]}"; do echo "  MISSING FILE: $n"; done
  status=1
fi

dupbase=supabase/duplicate_numbers_baseline.txt
dups=()
while read -r num; do
  [[ -n "$num" ]] || continue
  if [[ -f "$dupbase" ]] && grep -qxF "$num" "$dupbase"; then continue; fi
  dups+=("$num")
done < <(ls supabase/migrations/*.sql | xargs -n1 basename | grep -oE '^[0-9]{4,8}' | sort | uniq -d)

if (( ${#dups[@]} > 0 )); then
  echo "::error::${#dups[@]} migration number(s) name more than one file, and are not in $dupbase"
  for d in "${dups[@]}"; do
    echo "  DUPLICATE $d: $(ls supabase/migrations | grep -E "^${d}_" | tr '\n' ' ')"
  done
  status=1
fi

if (( status == 0 )); then
  echo "every migration is named, every named migration exists, and no number names two files"
fi
exit "$status"
