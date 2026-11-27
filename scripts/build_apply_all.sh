#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# يولّد supabase/APPLY_ALL.sql: ملف واحد يضم الترحيلات 0001…0035 بالترتيب،
# ثم يسجّلها في supabase_migrations.schema_migrations، ثم يشغّل الفحص النهائي.
#
# الملف الناتج يُلصق مرة واحدة في محرّر SQL بلوحة Supabase ويُشغَّل بـRun —
# بلا CLI وبلا كلمة مرور قاعدة بيانات وبلا توكن.
#
#   bash scripts/build_apply_all.sh
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OUT="supabase/APPLY_ALL.sql"
MIGRATIONS=$(ls supabase/migrations/*.sql | wc -l | tr -d ' ')
# نطاق الترحيلات يُحسب من الملفات نفسها، كي لا تتأخر الترويسة عن الواقع.
FIRST=$(basename "$(ls supabase/migrations/*.sql | head -1)" | cut -c1-4)
LAST=$(basename "$(ls supabase/migrations/*.sql | tail -1)" | cut -c1-4)

{
  cat <<HEADER
-- ===========================================================================
-- توصّلني — Tawsellni: تطبيق المخطط كاملًا بنقرة واحدة
-- ===========================================================================
-- يضم هذا الملف: الترحيلات ${FIRST}…${LAST} (${MIGRATIONS} ملفًا) بالترتيب + تسجيلها في سجل الـCLI +
-- فحصًا نهائيًا. لا يحتاج سطر أوامر، ولا كلمة مرور قاعدة بيانات، ولا توكن.
--
-- الخطوات:
--   1) Dashboard → SQL Editor → New query
--   2) الصق هذا الملف كاملًا (Ctrl/Cmd+A ثم Ctrl/Cmd+V)
--   3) اضغط Run (أو Ctrl/Cmd+Enter) وانتظر انتهاء التنفيذ
--   4) آخر نتيجة يجب أن تكون: result = OK — المخطط جاهز
--
-- كل العبارات idempotent: إعادة التشغيل آمنة ولا تحذف أي بيانات.
-- ===========================================================================

HEADER

  for f in supabase/migrations/*.sql; do
    base="$(basename "$f" .sql)"
    printf '\n-- ---------------------------------------------------------------------------\n'
    printf -- '-- %s\n' "$base"
    printf -- '-- ---------------------------------------------------------------------------\n'
    cat "$f"
    printf '\n'
  done

  printf '\n-- ---------------------------------------------------------------------------\n'
  printf -- '-- سجل الترحيلات: يمنع supabase db push لاحقًا من إعادة تطبيق ما طُبّق\n'
  printf -- '-- ---------------------------------------------------------------------------\n'
  printf 'create schema if not exists supabase_migrations;\n'
  printf 'create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);\n'
  for f in supabase/migrations/*.sql; do
    base="$(basename "$f" .sql)"
    ver="${base%%_*}"
    name="${base#*_}"
    printf "insert into supabase_migrations.schema_migrations (version, name) values ('%s', '%s') on conflict (version) do nothing;\n" "$ver" "$name"
  done

  printf '\n-- ---------------------------------------------------------------------------\n'
  printf -- '-- فحص المخطط: كل الصفوف يجب أن تكون OK، والصف الأخير schema_ready = 1\n'
  printf -- '-- ---------------------------------------------------------------------------\n'
  cat supabase/verify_migrations.sql
  printf '\n'

  cat <<FOOTER

-- ---------------------------------------------------------------------------
-- النتيجة النهائية (هذا آخر ما يظهر في محرّر SQL):
--   result = OK — المخطط جاهز   وجدول migrations_recorded = ${MIGRATIONS}
-- ---------------------------------------------------------------------------
select
  case
    when to_regclass('public.app_settings') is not null then 'OK — المخطط جاهز'
    else 'MISSING — المخطط غير مكتمل، أعد تشغيل الملف كاملًا'
  end as result,
  (select count(*) from pg_tables where schemaname = 'public') as public_tables,
  (select count(*) from pg_class c
     join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relrowsecurity) as rls_tables,
  (select count(*) from supabase_migrations.schema_migrations) as migrations_recorded;
FOOTER
} > "$OUT"

BYTES=$(wc -c < "$OUT" | tr -d ' ')
printf '  ✓ %s — %s ملف ترحيل، %s بايت\n' "$OUT" "$MIGRATIONS" "$BYTES"
