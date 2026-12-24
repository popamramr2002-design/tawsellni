#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# scripts/replay_migrations.sh — replay the whole history into a fresh database
# ═══════════════════════════════════════════════════════════════════════════
# The question this answers is not "does the app work" — CI already answers that
# against a schema that was applied by hand over months. The question is whether
# this repository is a true record of production: could a new environment be
# built from these files alone?
#
# It applies `supabase/migrations/*.sql` in filename order to a database that
# starts empty except for the Supabase shim in `supabase/tests/bootstrap.sql`,
# and it keeps going after a failure so one run produces the whole list of what
# breaks and in what order. A file that fails is reported with its error; the
# files after it still run, because a later failure is often a consequence worth
# seeing.
#
# It reads supabase/migrations only. supabase/prepared/ holds migrations that
# wait for a decision; folding them in would make the fingerprint mean
# "production versus the record plus two things nobody agreed to".
#
# It reads supabase/migrations only — AND, when supabase/replay_order.txt exists,
# only the files that file names. The directory listing is the fallback for a
# tree without a replay_order.txt, not the rule. So a migration dropped into
# supabase/migrations/ that nobody adds to replay_order.txt is never run and is
# never reported as missing: the run stays green, the file count goes up by
# nothing, and a fresh database comes up without it. Three migrations were in
# that state on 2026-12-23 (20270157, 20270158, 20270159) and a green replay had
# nothing to say about any of them. If you add a migration, name it there in the
# same commit, and check that the replay's own report prints its filename.
#
# It never edits a migration. A file that was applied differently in production
# than it is written is a fact about production, and rewriting the file would
# hide the one thing this is meant to find.
#
# Usage:
#   DATABASE_URL=postgres://... bash scripts/replay_migrations.sh [outdir]
# ═══════════════════════════════════════════════════════════════════════════
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OUT="${1:-/tmp/migrations-replay}"
mkdir -p "$OUT"
REPORT="$OUT/replay-report.txt"
: > "$REPORT"

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "DATABASE_URL is not set" >&2
  exit 2
fi

psql_q() { psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -X -A -t "$@"; }

echo "bootstrap: $(date -u +%FT%TZ)" | tee -a "$REPORT"
if ! psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -X -f supabase/tests/bootstrap.sql >>"$REPORT" 2>&1; then
  echo "BOOTSTRAP FAILED — the shim itself did not apply; nothing below is meaningful" | tee -a "$REPORT"
  exit 1
fi

total=0
failed=0
failed_files=()

# The order comes from supabase/replay_order.txt when it exists: the numbers are
# history, not order, and that file is where the difference is written down.
if [[ -f supabase/replay_order.txt ]]; then
  ORDER_FILE=supabase/replay_order.txt
else
  ORDER_FILE=<(ls supabase/migrations/*.sql | sort)
fi

# Two migrations may not share a number. A duplicate makes the order ambiguous —
# the same number applied twice, or one silently treated as the other — and the
# only reason it has not bitten us is luck: 20270161, 20270170 and 20270171 each
# named two different files at some point. A number is an identity here, not a
# hint, so a duplicate fails the way an unnamed file fails.
# Numbers already duplicated in history are listed in
# supabase/duplicate_numbers_baseline.txt so the gate can be added without
# pretending they are fine. A number that appears in that file is reported and
# tolerated; a NEW duplicate fails. Lowering the baseline is progress, raising it
# is the thing this gate exists to stop.
dupbase=supabase/duplicate_numbers_baseline.txt
dupnew=0
for num in $(ls supabase/migrations/*.sql | xargs -n1 basename | grep -oE '^[0-9]{4,8}' | sort | uniq -d); do
  files="$(ls supabase/migrations | grep -E "^${num}_" | tr '\n' ' ')"
  if [[ -f "$dupbase" ]] && grep -qxF "$num" "$dupbase"; then
    printf 'known   %s (%s) — listed in %s\n' "$num" "$files" "$dupbase" >> "$REPORT"
    continue
  fi
  printf 'DUPLICATE %s (%s) — two migrations share a number; rename one\n' "$num" "$files" >> "$REPORT"
  dupnew=$((dupnew + 1))
done
if (( dupnew > 0 )); then
  failed=$((failed + dupnew))
  printf 'duplicate numbers %s (new; see the DUPLICATE lines above)\n' "$dupnew" | tee -a "$REPORT"
fi

for name in $(grep -v '^#' "$ORDER_FILE" | grep -v '^$' | grep -v '^skip '); do
  file="supabase/migrations/$name"
  if [[ ! -f "$file" ]]; then
    printf 'MISSING %s (listed in replay_order.txt, not in supabase/migrations)\n' "$name" >> "$REPORT"
    failed=$((failed + 1))
    continue
  fi
  total=$((total + 1))
  err="$OUT/$(basename "$file").err"
  if psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -X -f "$file" >"$OUT/$(basename "$file").log" 2>"$err"; then
    printf 'ok      %s\n' "$file" >> "$REPORT"
  else
    failed=$((failed + 1))
    failed_files+=("$file")
    {
      printf 'FAILED  %s\n' "$file"
      sed -e 's/^/          /' "$err" | head -8
    } >> "$REPORT"
  fi
done

# A migration that exists but is named nowhere is invisible: it never runs, it
# never fails, and a fresh database comes up without it. That is how
# 20270160_address_book.sql (the address book, 66 screens) and
# 20270161_dish_units_as_rows.sql (the menu units) reached production missing
# while this job stayed green. Naming a file in replay_order.txt — or skipping it
# there with a reason — is the only way to be silent about it.
unnamed=0
if [[ "$ORDER_FILE" == "supabase/replay_order.txt" ]]; then
  for f in supabase/migrations/*.sql; do
    name="$(basename "$f")"
    if grep -qxF "$name" "$ORDER_FILE"; then continue; fi
    if grep -qxF "skip $name" "$ORDER_FILE"; then continue; fi
    printf 'UNNAMED %s (in supabase/migrations, named nowhere in replay_order.txt)\n' "$name" >> "$REPORT"
    failed=$((failed + 1))
    failed_files+=("$f")
    unnamed=$((unnamed + 1))
  done
fi
if (( unnamed > 0 )); then
  printf 'unnamed %s (in supabase/migrations, named nowhere in replay_order.txt)\n' "$unnamed" | tee -a "$REPORT"
fi

echo "" | tee -a "$REPORT"
skipped=$(grep -c '^skip ' "$ORDER_FILE" || true)
if (( skipped > 0 )); then
  printf 'skipped %s (listed with a reason in replay_order.txt)\n' "$skipped" | tee -a "$REPORT"
fi
echo "replayed $total files, $failed failed" | tee -a "$REPORT"

if (( failed > 0 )); then
  echo "" | tee -a "$REPORT"
  echo "files that did not replay:" | tee -a "$REPORT"
  printf '  %s\n' "${failed_files[@]}" | tee -a "$REPORT"
fi

# The fingerprint of what the replay produced. Comparing it with the database
# that serves customers is the second half of the job, and it only means
# anything when the replay itself is clean.
psql "$DATABASE_URL" -X -A -F ' | ' -f scripts/schema_fingerprint.sql > "$OUT/schema_fingerprint.txt" 2>>"$REPORT"
echo "fingerprint: $(wc -l < "$OUT/schema_fingerprint.txt") lines in $OUT/schema_fingerprint.txt" | tee -a "$REPORT"

exit $(( failed > 0 ? 1 : 0 ))
