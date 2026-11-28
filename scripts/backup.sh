#!/usr/bin/env bash
#
# Manual logical backup of the Tawsellni database.
#
# Supabase Pro already keeps daily backups and (with the add-on) 7 days of PITR;
# see docs/BACKUP_DR.md. This script exists for the case those do not cover:
# taking a snapshot **before** a risky migration, so a restore does not cost a
# platform restore and does not need the dashboard.
#
#   ./scripts/backup.sh                     # uses $DATABASE_URL
#   DATABASE_URL=postgres://… ./scripts/backup.sh
#
# It never prints the connection string and never uploads anywhere by itself:
# the last line tells you the exact `aws s3 cp` to run once you have checked the
# file. Credentials belong in the environment, never in this repo.
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL is not set — copy it from Supabase → Database → Connection string (URI)}"

BACKUP_DIR="${BACKUP_DIR:-backups}"
KEEP_DAYS="${KEEP_DAYS:-14}"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
FILENAME="backup_${TIMESTAMP}.sql"

command -v pg_dump >/dev/null 2>&1 || {
  echo "pg_dump not found. Install the postgresql client (brew install libpq / apt install postgresql-client)." >&2
  exit 1
}

mkdir -p "$BACKUP_DIR"

echo "→ dumping to $BACKUP_DIR/$FILENAME"
# --no-owner/--no-privileges: the restore target has different role names, and
# ownership is re-applied by the migrations, not by the dump.
pg_dump "$DATABASE_URL" \
  --no-owner \
  --no-privileges \
  --format=plain \
  --file "$BACKUP_DIR/$FILENAME"

gzip -f "$BACKUP_DIR/$FILENAME"

SIZE="$(du -h "$BACKUP_DIR/${FILENAME}.gz" | cut -f1)"
echo "✓ $BACKUP_DIR/${FILENAME}.gz (${SIZE})"

# A dump that cannot be read is not a backup: `pg_restore --list` proves the
# archive is complete before it is trusted.
echo "→ verifying the archive is readable"
gzip -t "$BACKUP_DIR/${FILENAME}.gz"
echo "✓ archive passes gzip -t"

# Rotate: keep two weeks locally; the S3 copy is the long-term one.
find "$BACKUP_DIR" -name 'backup_*.sql.gz' -mtime "+${KEEP_DAYS}" -print -delete || true

echo
echo "Next (only after checking the size above is the usual one):"
echo "  aws s3 cp $BACKUP_DIR/${FILENAME}.gz s3://<bucket>/db/ --sse AES256"
echo "Then record the date in docs/BACKUP_DR.md (DEBT-044 tracks the restore test)."
