#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# ربط مشروع Supabase بهذا المستودع، وتطبيق الترحيلات، ونشر الدوال.
# لا يكتب أي سر داخل ملف، ولا يطبع أي كلمة مرور.
#
# ثلاثة طرق — يُختار تلقائيًا حسب المتغيرات الموجودة:
#
#   (أ) connection string — لا يحتاج توكن حساب ولا `supabase link`:
#       SUPABASE_DB_URL   (أو DATABASE_URL) = رابط Postgres من اللوحة
#                          Dashboard → Settings → Database → Connection string
#
#   (ب) Management API — توكن حساب فقط، بلا كلمة مرور قاعدة البيانات:
#       SUPABASE_ACCESS_TOKEN   توكن الحساب (Dashboard → Account → Access Tokens)
#       SUPABASE_PROJECT_REF    معرّف المشروع (20 حرفًا في رابط اللوحة)
#       يطبّق الترحيلات عبر POST /v1/projects/<ref>/database/query (نفس ما ينفّذه
#       محرّر SQL في اللوحة)، ثم يسجّلها في supabase_migrations.schema_migrations
#       ليبقى `supabase db push` متوافقًا لاحقًا. لا يحتاج CLI للترحيلات.
#
#   (ج) ربط بالـCLI — يحتاج ثلاثة متغيرات:
#       SUPABASE_ACCESS_TOKEN   توكن الحساب (Dashboard → Account → Access Tokens)
#       SUPABASE_PROJECT_REF    معرّف المشروع (20 حرفًا في رابط اللوحة)
#       SUPABASE_DB_PASSWORD    كلمة مرور قاعدة البيانات
#
# الأولوية عند وجود أكثر من طريق: connection string ← Management API ← CLI link.
#
# الاستخدام:
#   bash scripts/supabase_link.sh --check     # تحقق من المتغيرات دون أي اتصال
#   bash scripts/supabase_link.sh             # push + verify (+ link/deploy/.env)
#
# خيارات:
#   --check                      تحقق فقط، بلا شبكة
#   --skip-push                  لا تطبّق الترحيلات
#   --skip-functions             لا تنشر Edge Functions
#   --no-env                     لا تُنشئ ملف .env
#   --allow-transaction-pooler   اسمح بمنفذ 6543 (غير موصى به للترحيلات)
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CHECK_ONLY=0
SKIP_PUSH=0
SKIP_FUNCTIONS=0
WRITE_ENV=1
ALLOW_TX_POOLER=0
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=1 ;;
    --skip-push) SKIP_PUSH=1 ;;
    --skip-functions) SKIP_FUNCTIONS=1 ;;
    --no-env) WRITE_ENV=0 ;;
    --allow-transaction-pooler) ALLOW_TX_POOLER=1 ;;
    -h|--help) awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
    *) echo "خيار غير معروف: $arg" >&2; exit 2 ;;
  esac
done

ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
step() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die()  { printf '\n\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# --- 0. اختيار الطريق ------------------------------------------------------
DB_URL="${SUPABASE_DB_URL:-${DATABASE_URL:-}}"
MODE=link
REF="${SUPABASE_PROJECT_REF:-}"
MASKED=""
if [[ -n "$DB_URL" ]]; then
  MODE=dburl
elif [[ -n "${SUPABASE_ACCESS_TOKEN:-}" && -n "$REF" ]]; then
  MODE=api
fi

# --- 1. الأدوات والمتغيرات -------------------------------------------------
if [[ "$MODE" == dburl ]]; then
  step "1/5 فحص connection string"
  [[ "$DB_URL" =~ ^postgres(ql)?:// ]] || die "SUPABASE_DB_URL يجب أن يبدأ بـ postgresql:// أو postgres:// (انسخه من اللوحة كما هو)."

  # تحليل آمن: لا يُطبع كامل الرابط أبدًا، فقط نسخة بلا كلمة مرور.
  eval "$(DB_URL_VALUE="$DB_URL" python3 - <<'PY'
import os, shlex
from urllib.parse import urlsplit, unquote

raw = os.environ["DB_URL_VALUE"].strip()
u = urlsplit(raw)
user = unquote(u.username or "")
password = unquote(u.password or "")
host = u.hostname or ""
try:
    port = u.port or 5432
except ValueError:
    port = 0
name = (u.path or "/postgres").lstrip("/") or "postgres"
ref = ""
if user.startswith("postgres."):
    ref = user.split(".", 1)[1]
elif host.startswith("db.") and host.endswith(".supabase.co"):
    ref = host[len("db."):-len(".supabase.co")]
masked = f"postgresql://{user}@{host}:{port}/{name}"
fields = {
    "DB_USER": user,
    "DB_HOST": host,
    "DB_PORT": str(port),
    "DB_NAME": name,
    "DB_REF": ref,
    "DB_MASKED": masked,
    "DB_HAS_PASSWORD": "1" if password else "0",
}
for k, v in fields.items():
    print(f"{k}={shlex.quote(v)}")
PY
)"

  [[ -n "$DB_USER" && -n "$DB_HOST" && "$DB_PORT" != 0 ]] \
    || die "تعذّر تحليل الرابط. تأكد أنه من نوع postgresql://user:password@host:port/db."
  [[ "$DB_HAS_PASSWORD" == 1 ]] \
    || die "الرابط بلا كلمة مرور. استخدم «Connection string» من اللوحة التي تحتوي كلمة المرور (لا تنسخ نسخة بلا كلمة مرور)."
  ok "الهدف: ${DB_MASKED}  (كلمة المرور مقروءة، لن تُطبع)"

  if [[ "$DB_PORT" == 6543 && "$ALLOW_TX_POOLER" -eq 0 ]]; then
    die "المنفذ 6543 هو Transaction pooler: لا يدعم كل عبارات DDL/prepared statements التي تحتاجها الترحيلات. استخدم Session pooler (5432) أو Direct connection، أو أضف --allow-transaction-pooler إن كنت تعرف ما تفعل."
  fi
  if [[ "$DB_HOST" == db.*.supabase.co ]]; then
    warn "الاتصال المباشر (db.<ref>.supabase.co) يعمل على IPv6 فقط؛ إن فشل الاتصال استخدم Session pooler (منفذ 5432) فهو IPv4."
  fi
  if [[ -n "${DB_REF:-}" && "$DB_REF" =~ ^[a-z0-9]{20}$ ]]; then
    REF="$DB_REF"
    ok "project ref من الرابط: $REF"
  else
    warn "لم يُستخرج project ref من الرابط — سيُطلب يدويًا لنشر الدوال (لا يؤثر على الترحيلات)."
  fi
elif [[ "$MODE" == api ]]; then
  step "1/5 فحص متغيرات Management API"
  [[ "$REF" =~ ^[a-z0-9]{20}$ ]] || die "SUPABASE_PROJECT_REF لا يبدو صحيحًا: المتوقع 20 حرفًا صغيرة/أرقام، وصل: ${#REF} حرفًا."
  ok "project ref: $REF"
  [[ "${SUPABASE_ACCESS_TOKEN:-}" == sbp_* ]] \
    || warn "التوكن لا يبدأ بـ sbp_ — تأكد أنه Personal Access Token وليس anon key."
  ok "access token: مضبوط (${#SUPABASE_ACCESS_TOKEN} حرفًا، لن يُطبع)"
  warn "هذا الطريق يستخدم endpoint تجريبيًا (Beta) من Management API: POST /v1/projects/$REF/database/query"
else
  step "1/6 فحص الأدوات والمتغيرات (طريق CLI)"
  [[ -n "$REF" ]] || die "لا SUPABASE_DB_URL ولا SUPABASE_PROJECT_REF. أضف أحدهما (الرابط أسهل: Settings → Database → Connection string)."
  [[ "$REF" =~ ^[a-z0-9]{20}$ ]] || die "SUPABASE_PROJECT_REF لا يبدو صحيحًا: المتوقع 20 حرفًا صغيرة/أرقام، وصل: ${#REF} حرفًا."
  ok "project ref: $REF"
fi

TOTAL=5
if [[ "$MODE" == link ]]; then TOTAL=6; fi

SUPABASE_CLI="${SUPABASE_CLI:-}"
if [[ -z "$SUPABASE_CLI" ]]; then
  if command -v supabase >/dev/null 2>&1; then
    SUPABASE_CLI="$(command -v supabase)"
  elif [[ -x /tmp/supa/node_modules/.bin/supabase ]]; then
    SUPABASE_CLI=/tmp/supa/node_modules/.bin/supabase
  fi
fi
if [[ -n "$SUPABASE_CLI" ]]; then
  ok "CLI: $("$SUPABASE_CLI" --version 2>/dev/null | head -1)"
elif [[ "$MODE" == api ]]; then
  warn "Supabase CLI غير مثبت — الترحيلات لا تحتاجه، لكن نشر Edge Functions سيُتخطّى."
else
  die "Supabase CLI غير مثبت. ثبّته:  npm i supabase --prefix /tmp/supa  ثم أعد التشغيل."
fi

if [[ "$MODE" == link ]]; then
  [[ -n "${SUPABASE_ACCESS_TOKEN:-}" ]] || die "SUPABASE_ACCESS_TOKEN غير مضبوط. أنشئه من Dashboard → Account → Access Tokens، أو استخدم connection string بدلًا منه (SUPABASE_DB_URL)."
  ok "access token: مضبوط (${#SUPABASE_ACCESS_TOKEN} حرفًا، لن يُطبع)"
  if [[ "$SKIP_PUSH" -eq 0 ]]; then
    [[ -n "${SUPABASE_DB_PASSWORD:-}" ]] || die "SUPABASE_DB_PASSWORD غير مضبوط (كلمة مرور قاعدة البيانات، تُستخدم لـ db push)."
    ok "db password: مضبوط"
  fi
fi

[[ -f supabase/config.toml ]] || die "supabase/config.toml مفقود."
[[ -d supabase/migrations ]] || die "supabase/migrations مفقود."
MIGRATIONS=$(ls supabase/migrations/*.sql | wc -l | tr -d ' ')
ok "config.toml + $MIGRATIONS ملف ترحيل"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  step "وضع --check: كل شيء جاهز، لم يُجرَ أي اتصال"
  case "$MODE" in
    dburl) MODE_DESC="connection string (بلا توكن وبلا link)" ;;
    api)   MODE_DESC="Management API (توكن فقط، بلا كلمة مرور قاعدة البيانات)" ;;
    *)     MODE_DESC="CLI link" ;;
  esac
  echo "  الطريق: $MODE_DESC"
  if [[ "$MODE" == dburl ]]; then
    echo "  سيُنفّذ عند التشغيل الكامل:"
    echo "    2/5  db push --dry-run على ${DB_MASKED}"
    echo "    3/5  db push --include-all ($MIGRATIONS ترحيل)"
    echo "    4/5  verify_migrations.sql (قراءة فقط)"
    echo "    5/5  .env + إرشادات الدوال"
  elif [[ "$MODE" == api ]]; then
    echo "  سيُنفّذ عند التشغيل الكامل:"
    echo "    2/5  فحص الاتصال: POST /v1/projects/$REF/database/query (select 1)"
    echo "    3/5  تطبيق $MIGRATIONS ترحيلًا بالترتيب + تسجيلها في schema_migrations"
    echo "    4/5  verify_migrations.sql (قراءة فقط)"
    echo "    5/5  .env (URL + anon key من الإدارة) + إرشادات الدوال"
  else
    echo "  سيُنفّذ عند التشغيل الكامل:"
    echo "    2/6  $SUPABASE_CLI link --project-ref $REF"
    echo "    3/6  $SUPABASE_CLI db push --dry-run ثم db push ($MIGRATIONS ترحيل)"
    echo "    4/6  $SUPABASE_CLI db query --file supabase/verify_migrations.sql"
    echo "    5/6  نشر 5 دوال (request-otp/verify-otp بلا JWT)"
    echo "    6/6  كتابة .env (URL + anon key فقط)"
  fi
  exit 0
fi

# --- مساعدات Management API (الطريق ب) ---------------------------------------
# كل دالة تطبع: سطر HTTP status ثم الجسم الخام. لا تُطبع قيمة التوكن أبدًا.
api_sql() { # $1 = ملف SQL، $2 = 1 للقراءة فقط (اختياري)
  REF_VALUE="$REF" python3 - "$1" "${2:-0}" <<'PY'
import json, os, sys, urllib.request, urllib.error

sql = open(sys.argv[1], encoding="utf-8").read()
payload = {"query": sql}
if sys.argv[2] == "1":
    payload["read_only"] = True
url = "https://api.supabase.com/v1/projects/%s/database/query" % os.environ["REF_VALUE"]
req = urllib.request.Request(url, data=json.dumps(payload).encode("utf-8"), method="POST")
req.add_header("Authorization", "Bearer " + os.environ["SUPABASE_ACCESS_TOKEN"])
req.add_header("Content-Type", "application/json")
try:
    with urllib.request.urlopen(req, timeout=300) as r:
        code, raw = r.status, r.read().decode("utf-8", "replace")
except urllib.error.HTTPError as e:
    code, raw = e.code, e.read().decode("utf-8", "replace")
except Exception as e:  # شبكة أو DNS أو مهلة
    code, raw = 0, json.dumps({"network_error": str(e)})
print(code)
print(raw)
PY
}

api_anon_key() { # يطبع المفتاح العام (publishable) أو لا شيء
  REF_VALUE="$REF" python3 - <<'PY'
import json, os, sys, urllib.request

url = "https://api.supabase.com/v1/projects/%s/api-keys?reveal=true" % os.environ["REF_VALUE"]
req = urllib.request.Request(url, method="GET")
req.add_header("Authorization", "Bearer " + os.environ["SUPABASE_ACCESS_TOKEN"])
try:
    with urllib.request.urlopen(req, timeout=60) as r:
        rows = json.load(r)
except Exception:
    sys.exit(0)
if isinstance(rows, dict):
    rows = rows.get("api_keys") or []
for row in rows or []:
    name = str(row.get("name") or "").lower()
    kind = str(row.get("type") or "").lower()
    if kind == "publishable" or name in ("anon", "publishable"):
        key = row.get("api_key") or ""
        if key:
            print(key)
            break
PY
}

TARGET_ARGS=()
if [[ "$MODE" == dburl ]]; then
  TARGET_ARGS=(--remote="$DB_URL")
elif [[ "$MODE" == link ]]; then
  step "2/6 supabase link"
  "$SUPABASE_CLI" link --project-ref "$REF" || die "فشل الربط. تحقق من التوكن وصلاحية الحساب على المشروع."
  ok "تم الربط ($(cat supabase/.temp/project-ref 2>/dev/null || echo "$REF"))"
  TARGET_ARGS=(--remote)
fi

# --- 3. الترحيلات ----------------------------------------------------------
if [[ "$MODE" == api ]]; then
  step "2/$TOTAL فحص الاتصال بـManagement API"
  PROBE_SQL="$(mktemp)"
  printf 'select 1 as ok;\n' > "$PROBE_SQL"
  RES="$(api_sql "$PROBE_SQL" 0)"
  rm -f "$PROBE_SQL"
  API_CODE="${RES%%$'\n'*}"
  API_BODY="${RES#*$'\n'}"
  case "$API_CODE" in
    200|201) ok "الاتصال ناجح (HTTP $API_CODE) — api.supabase.com/v1/projects/$REF" ;;
    401) die "التوكن مرفوض (401). أنشئ Personal Access Token صالحًا من Account → Access Tokens وأضفه باسم SUPABASE_ACCESS_TOKEN." ;;
    403) die "التوكن بلا صلاحية database_write (403). أنشئ توكنًا بصلاحية Database → Read-write، أو استخدم classic token." ;;
    404) die "المشروع غير موجود (404). تحقّق من SUPABASE_PROJECT_REF=$REF (20 حرفًا صغيرة/أرقام من رابط اللوحة)." ;;
    429) die "تجاوزت حد الطلبات (429). انتظر دقيقة وأعد المحاولة." ;;
    0)   die "تعذّر الوصول إلى api.supabase.com: $(printf '%s' "$API_BODY" | cut -c1-300)" ;;
    *)   die "فشل الفحص (HTTP $API_CODE): $(printf '%s' "$API_BODY" | cut -c1-400)" ;;
  esac

  if [[ "$SKIP_PUSH" -eq 0 ]]; then
    step "3/$TOTAL تطبيق الترحيلات عبر Management API ($MIGRATIONS ملفًا بالترتيب)"
    FAILED=""
    for f in supabase/migrations/*.sql; do
      base="$(basename "$f" .sql)"
      RES="$(api_sql "$f" 0)"
      API_CODE="${RES%%$'\n'*}"
      API_BODY="${RES#*$'\n'}"
      if [[ "$API_CODE" == 429 ]]; then
        warn "429 على $base — انتظار 5 ثوانٍ ثم إعادة المحاولة"
        sleep 5
        RES="$(api_sql "$f" 0)"
        API_CODE="${RES%%$'\n'*}"
        API_BODY="${RES#*$'\n'}"
      fi
      if [[ "$API_CODE" == 200 || "$API_CODE" == 201 ]]; then
        ok "$base"
      else
        FAILED="$base"
        printf '\n\033[31m✗ فشل %s (HTTP %s)\033[0m\n%s\n' "$base" "$API_CODE" "$(printf '%s' "$API_BODY" | cut -c1-2000)" >&2
        break
      fi
    done
    [[ -z "$FAILED" ]] || die "توقّف التطبيق عند $FAILED. الملفات السابقة طُبّقت، والترحيلات idempotent فإعادة التشغيل بعد الإصلاح آمنة."

    step "3/$TOTAL تسجيل الترحيلات في سجل CLI"
    HIST_SQL="$(mktemp)"
    {
      printf 'create schema if not exists supabase_migrations;\n'
      printf 'create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);\n'
      for f in supabase/migrations/*.sql; do
        base="$(basename "$f" .sql)"
        ver="${base%%_*}"
        name="${base#*_}"
        printf "insert into supabase_migrations.schema_migrations (version, name) values ('%s', '%s') on conflict (version) do nothing;\n" "$ver" "$name"
      done
    } > "$HIST_SQL"
    RES="$(api_sql "$HIST_SQL" 0)"
    rm -f "$HIST_SQL"
    API_CODE="${RES%%$'\n'*}"
    if [[ "$API_CODE" == 200 || "$API_CODE" == 201 ]]; then
      ok "سُجّلت $MIGRATIONS نسخة في supabase_migrations.schema_migrations (on conflict do nothing)"
    else
      warn "تعذّر تسجيل السجل (HTTP $API_CODE) — الترحيلات نفسها مطبّقة؛ db push لاحقًا قد يعيد تطبيقها وهي idempotent."
    fi

    step "4/$TOTAL verify_migrations.sql"
    RES="$(api_sql supabase/verify_migrations.sql 0)"
    API_CODE="${RES%%$'\n'*}"
    API_BODY="${RES#*$'\n'}"
    [[ "$API_CODE" == 200 || "$API_CODE" == 201 ]] \
      || die "فشل تشغيل سكربت التحقق (HTTP $API_CODE): $(printf '%s' "$API_BODY" | cut -c1-600)"
    printf '%s' "$API_BODY" | python3 -m json.tool 2>/dev/null || printf '%s\n' "$API_BODY"
    echo "  تأكد أن كل الصفوف status=OK وأن schema_ready=1 قبل المتابعة."
  else
    warn "تم تخطي الترحيلات (--skip-push)"
  fi
elif [[ "$SKIP_PUSH" -eq 0 ]]; then
  step "3/$([[ "$MODE" == dburl ]] && echo 5 || echo 6) db push ($MIGRATIONS ترحيل)"
  echo "-- معاينة (dry-run) --"
  "$SUPABASE_CLI" db push "${TARGET_ARGS[@]}" --dry-run --yes \
    || die "فشل الاتصال أو المعاينة. راجع supabase/TROUBLESHOOTING.md (البند 11 لـconnection string، 10 لتاريخ الترحيلات)."
  echo "-- تطبيق --"
  "$SUPABASE_CLI" db push "${TARGET_ARGS[@]}" --include-all --yes \
    || die "فشل تطبيق الترحيلات: راجع supabase/TROUBLESHOOTING.md (البند 1/2/4/11)."
  ok "طُبّقت الترحيلات"

  step "4/$([[ "$MODE" == dburl ]] && echo 5 || echo 6) verify_migrations.sql"
  if [[ "$MODE" == dburl ]]; then
    "$SUPABASE_CLI" db query "${TARGET_ARGS[@]}" --read-only --file supabase/verify_migrations.sql \
      || die "فشل تشغيل سكربت التحقق: راجع supabase/TROUBLESHOOTING.md (البند 3)."
  else
    "$SUPABASE_CLI" db query "${TARGET_ARGS[@]}" --read-only --file supabase/verify_migrations.sql --yes \
      || die "فشل تشغيل سكربت التحقق: راجع supabase/TROUBLESHOOTING.md (البند 3)."
  fi
  echo "  تأكد أن كل الصفوف status=OK وأن schema_ready=1 قبل المتابعة."
else
  warn "تم تخطي الترحيلات (--skip-push)"
fi

# --- 5. الدوال -------------------------------------------------------------
CAN_DEPLOY_FUNCTIONS=1
[[ -n "${SUPABASE_ACCESS_TOKEN:-}" && -n "$REF" ]] || CAN_DEPLOY_FUNCTIONS=0
[[ -n "$SUPABASE_CLI" ]] || CAN_DEPLOY_FUNCTIONS=0
[[ "$SKIP_FUNCTIONS" -eq 1 ]] && CAN_DEPLOY_FUNCTIONS=0

if [[ "$MODE" == dburl && "$CAN_DEPLOY_FUNCTIONS" -eq 1 ]]; then
  "$SUPABASE_CLI" link --project-ref "$REF" >/dev/null 2>&1 || warn "تعذّر link — سأمرّر --project-ref مباشرة."
fi

if [[ "$CAN_DEPLOY_FUNCTIONS" -eq 1 ]]; then
  step "5/$TOTAL نشر Edge Functions"
  for fn in request-otp verify-otp validate-pin trigger-sos share-ride; do
    case "$fn" in
      request-otp|verify-otp)
        "$SUPABASE_CLI" functions deploy "$fn" --project-ref "$REF" --no-verify-jwt --yes >/dev/null \
          || die "فشل نشر $fn"
        ok "$fn (verify_jwt=false — تعمل قبل وجود جلسة)" ;;
      *)
        "$SUPABASE_CLI" functions deploy "$fn" --project-ref "$REF" --yes >/dev/null || die "فشل نشر $fn"
        ok "$fn (verify_jwt=true)" ;;
    esac
  done
else
  warn "تم تخطي نشر الدوال (بلا access token أو --skip-functions)"
  if [[ "$MODE" == dburl ]]; then
    echo "    connection string لا ينشر Edge Functions (النشر يحتاج Management API)."
    echo "    إمّا أضف SUPABASE_ACCESS_TOKEN، أو انشر الخمس من اللوحة:"
    echo "      Dashboard → Edge Functions → Deploy a new function → ألصق محتوى كل مجلد في supabase/functions/."
    echo "    واضبط verify_jwt=false لـ request-otp و verify-otp من إعدادات كل دالة."
  fi
fi

# --- 6. .env ---------------------------------------------------------------
if [[ "$WRITE_ENV" -eq 1 && ! -f .env ]]; then
  step "6/$TOTAL كتابة .env (المفتاح العام فقط)"
  ANON="${SUPABASE_ANON_KEY:-}"
  if [[ -z "$ANON" && -n "${SUPABASE_ACCESS_TOKEN:-}" && -n "$SUPABASE_CLI" && -n "$REF" ]]; then
    KEYS_JSON=$("$SUPABASE_CLI" projects api-keys --project-ref "$REF" --output json 2>/dev/null || true)
    if [[ -n "$KEYS_JSON" ]]; then
      ANON=$(printf '%s' "$KEYS_JSON" | python3 -c '
import json,sys
data=json.load(sys.stdin)
rows=data if isinstance(data,list) else data.get("api_keys",[])
for r in rows:
    if str(r.get("name","")).lower() in ("anon","publishable") or "anon" in str(r.get("name","")).lower():
        print(r.get("api_key","")); break
' 2>/dev/null || true)
    fi
  fi
  if [[ -z "$ANON" && -n "${SUPABASE_ACCESS_TOKEN:-}" && -n "$REF" ]]; then
    ANON="$(api_anon_key || true)"
  fi
  if [[ -n "$ANON" && -n "$REF" ]]; then
    cat > .env <<EOF
# مُنشأ بواسطة scripts/supabase_link.sh — لا تُضِف أسرارًا هنا (هذا الملف مستثنى من git).
SUPABASE_URL=https://${REF}.supabase.co
SUPABASE_ANON_KEY=${ANON}
DEMO_MODE=false
EOF
    ok ".env كُتب: https://${REF}.supabase.co"
  elif [[ -n "$REF" ]]; then
    warn "تعذّر قراءة المفتاح العام (لا access token ولا SUPABASE_ANON_KEY)."
    echo "    أمامك طريقان، وكلاهما لا يضع سرًا في المحادثة:"
    echo "      أ) Dashboard → Settings → API keys → انسخ anon/publishable، ثم:"
    echo "         - ألصقه في شاشة «ربط مشروع Supabase» داخل التطبيق (/connect)، أو"
    echo "         - أضف SUPABASE_ANON_KEY في أسرار المشروع وأعد تشغيل السكربت."
    echo "      ب) في .env يدويًا:"
    echo "         SUPABASE_URL=https://${REF}.supabase.co"
    echo "         SUPABASE_ANON_KEY=<anon key>"
  else
    warn "لا project ref معروف — املأ .env يدويًا من اللوحة."
  fi
else
  warn "تم تخطي .env (موجود مسبقًا أو --no-env)"
fi

# --- الخطوات اليدوية -------------------------------------------------------
step "تم — المتبقي يدويًا"
cat <<'EOF'
  1) أسرار الدوال (لا تُكتب في المستودع): من اللوحة → Edge Functions → Secrets، أو
       supabase secrets set WHATSAPP_TOKEN=… WHATSAPP_PHONE_ID=… WHATSAPP_TEMPLATE=otp_ar \
         SMS_PROVIDER_URL=… SMS_PROVIDER_TOKEN=… SMS_SENDER=Tawsellni \
         OTP_PEPPER=… OTP_PASSWORD_SECRET=… OTP_DEBUG=false
  2) املأ بلوك التوقيع في supabase/VERIFICATION_CHECKLIST.md بعد السيناريوهات الثلاثة.
  3) ربط التطبيق بالعميل: /connect (URL + anon key) أو --dart-define.
  4) راجع الفجوة المعروفة: لا ترحيل يضيف جداول إلى supabase_realtime بعد (بند 7 في الـchecklist).
EOF

echo
echo "الخطوة التالية: نفّذ السيناريوهات اليدوية الثلاثة، ثم قل «تم الـcheckpoint بنجاح» لبدء Step 6."
