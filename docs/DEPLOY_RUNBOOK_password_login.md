# Runbook — password sign-in, 6-digit codes, lockouts (9am release)

Read §0, then follow the steps in order. Every step has: what you run, what you
should see, and what it means if you see something else. Stop at the first
surprise and read §6 (rollback) — the state is recoverable at every step.

Patches: `0001` migration, `0002` functions, `0003` app, `0004` admin, `0005`
docs, `0006` this runbook. Apply them on a branch, merge to `main` only after CI
is green.

---

## 0. Before you start (5 minutes)

| | |
|---|---|
| **Window** | ~20 minutes. The OTP path is down for the gap between step 2 and step 3 (see §0.1). |
| **Freeze** | Nobody else deploys `main`, the app, or the admin panel during the window. |
| **Test number** | One number you can receive a code on, and one number that is **not** a real customer's for the lockout test: `01000000001`. The lockout test blocks that number for 15 minutes — never use a customer's. |
| **Shell** | `export SUPABASE_URL=… ANON=<anon key> REF=<project ref>` |
| **CLI** | `npx --yes supabase@2 --version`, logged in (`SUPABASE_ACCESS_TOKEN`), project linked. |

### 0.1 The one thing that is not atomic

The app and the two OTP functions must agree on the code length: the old app
cannot type six digits, the new app will not accept four. **There is no order
that avoids a short gap**, so the plan is: functions (step 2) immediately
followed by the app (step 3), inside one window, with the OTP path treated as
down in between. Realistic gap: 5–15 minutes for the web build, longer for store
builds — if the app ships through the stores, do the functions **after** the
store build is approved and live, not before.

If you want zero downtime instead, say so and I will produce a bridge patch
(`verify-otp` accepts a 4-digit code only while the stored row's hash matches a
4-digit one, and the new app's field accepts 4–6 during the switch). It is a
deliberate, temporary exception to "six digits everywhere".

---

## 1. Migration — apply, then verify

**Run** (either one):

```bash
# a) CLI
npx --yes supabase@2 db push --project-ref "$REF"
# b) or paste supabase/migrations/20270149_password_login.sql into the SQL editor and Run
```

**Verify** — paste this in the SQL editor; all four must answer as shown:

```sql
-- 1. the column exists
select column_name from information_schema.columns
 where table_schema='public' and table_name='users' and column_name='password_set_at';
-- expect: password_set_at

-- 2. the switch exists and is on
select key, value from public.app_settings where key = 'otp_login_enabled';
-- expect: otp_login_enabled | true

-- 3. the guard table exists, and no client can read it
select has_table_privilege('anon','public.login_guard','select') as anon_can_read,
       has_table_privilege('authenticated','public.login_guard','select') as user_can_read;
-- expect: false | false

-- 4. the five functions exist
select proname from pg_proc
 where proname in ('login_guard_block','login_guard_fail','login_guard_clear',
                   'admin_password_coverage','admin_login_lockouts')
 order by 1;
-- expect: all five
```

**If instead you see** `relation "public.login_guard" does not exist` → the file
did not run to the end; run it again (it is idempotent). If `anon_can_read` is
`true`, stop: the guard table is readable by the app's key, which means a client
could erase its own lockout. Do not deploy the functions; tell me.

**Nothing in this migration touches existing data**: one new column (NULL for
everyone), one new settings row, one new table, five new functions. Re-running it
is safe.

---

## 2. Functions — deploy the four

**Run**, one at a time, in this order:

```bash
npx --yes supabase@2 functions deploy request-otp         --project-ref "$REF"
npx --yes supabase@2 functions deploy verify-otp          --project-ref "$REF"
npx --yes supabase@2 functions deploy login-with-password --project-ref "$REF"
npx --yes supabase@2 functions deploy set-password        --project-ref "$REF"
```

`request-otp` and `verify-otp` must both be deployed, and in the same minute:
deploying one alone leaves the pair disagreeing about the code length.

**Verify:**

```bash
npx --yes supabase@2 functions list --project-ref "$REF"
# expect: request-otp, verify-otp, login-with-password, set-password — all ACTIVE,
# and the two new ones present at all (they never existed before)

# a function that is deployed answers 422 for a malformed body; 404 means not deployed
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$SUPABASE_URL/functions/v1/login-with-password" \
  -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' -d '{}'
# expect: 422
```

**If you see** `404` → that function is not deployed (wrong ref, or the CLI
targeted another project). `401` → the function's "Verify JWT" setting is on;
`login-with-password`, `request-otp` and `verify-otp` must run with it **off**
(they authenticate by themselves) — same as before this change.

---

## 3. App — build and ship

**Run** (web):

```bash
bash scripts/build_web_pages.sh
# output: build/web
```

or APK via GitHub Actions `build-apk.yml` / locally:

```bash
flutter build apk --release --split-per-abi \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_ANON_KEY="$ANON"
```

**Verify** on a real phone, on the login screen:

- a **كلمة المرور** field under the phone number, with a number pad and an eye;
- the button reads **تسجيل الدخول** and stays disabled until the number is 11
  digits and the password is 8;
- below it, **الدخول بكود تحقق على واتساب** (the code is still offered, same
  screen — this is the switch's default state).

**If instead** the code button is missing and a grey box says «الدخول بكود التحقق
متوقف حاليًا من الإدارة» → the switch is off in the database; check step 1.2.

---

## 4. Admin panel

**Run:**

```bash
cd admin
npm run typecheck && npm test && npm run build
# then the Freebuff Sites prepare_next step, then:
npm run verify:sites
# publish manifest.json to preview first, then production (admin/DEPLOYMENT.md)
```

**Verify:** open **أكواد الدخول** (`/otp`). Two switches now:

1. **الدخول بكود التحقق** (new) — on, with a hint that says how many accounts
   still have no password.
2. **وضع الإرسال اليدوي** — unchanged, still off by default.

Below them, the waiting-requests list. If it is empty and the manual switch is
on, that is correct at this hour.

**If instead** you see «تقرير كلمات المرور مش مثبّت على قاعدة البيانات» → step 1
did not finish; the panel is working but the coverage count is missing.

---

## 5. Proof it works — the five curls

Set `P=01012345678` to a number you control. Paste as-is.

```bash
# 1. ask for a code (the path that works today)
curl -s -X POST "$SUPABASE_URL/functions/v1/request-otp" \
  -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
  -d '{"phone":"01012345678","channel":"whatsapp"}' | jq
```
**Expect** `200` with `resend_after: 45` (automatic delivery) **or**
`{"ok":true,"status":"request_received","delivery":"manual"}` (manual mode is on,
so the code is on the `/otp` page) **or** `403 {"error":"otp_disabled"}` if the
new switch is off. Anything else: §6.

```bash
# 2. a wrong 6-digit code — three times; the third spends that code
for i in 1 2 3; do
  curl -s -o /tmp/otp.json -w "%{http_code} " -X POST "$SUPABASE_URL/functions/v1/verify-otp" \
    -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
    -d '{"phone":"01012345678","code":"000000"}'; cat /tmp/otp.json; echo;
done
```
**Expect** `401 {"error":"invalid_code","attempts_left":4,…}`, then
`401 …"attempts_left":3`, then `400 {"error":"code_exhausted","code_attempts_left":0}`.
The third answer is the code dying — that is the per-code budget working.

```bash
# 3. five wrong passwords on a number that is NOT a customer's → lockout
for i in 1 2 3 4 5; do
  curl -s -o /tmp/pw.json -w "%{http_code} " -X POST "$SUPABASE_URL/functions/v1/login-with-password" \
    -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
    -d '{"phone":"01000000001","password":"00000001"}'; cat /tmp/pw.json; echo;
done
```
**Expect** four `401 {"error":"invalid_credentials","attempts_left":…}` and the
fifth `429 {"error":"too_many_attempts","retry_after":900,"locked_until":"…"}`.
That `900` is the number the screen shows as «جرّب تاني بعد 15 دقيقة».

```bash
# 4. the sixth try is refused without checking anything
curl -s -X POST "$SUPABASE_URL/functions/v1/login-with-password" \
  -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
  -d '{"phone":"01000000001","password":"00000001"}' | jq
```
**Expect** `429` again, same `retry_after` — the lock is not extended by hammering.

```bash
# 5. the switch, from the server's side: turn the code path off in /otp, then
curl -s -X POST "$SUPABASE_URL/functions/v1/request-otp" \
  -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
  -d '{"phone":"01012345678","channel":"whatsapp"}' | jq
```
**Expect** `403 {"error":"otp_disabled"}`, and the login screen stops offering the
code on the next load. **Turn the switch back on afterwards.**

Clean up the lockout you just created (it expires by itself in 15 minutes, but):

```sql
delete from public.login_guard where subject = 'phone:201000000001';
select * from public.admin_login_lockouts();  -- run as an admin session; expect no rows
-- the IP counter from those five calls is one of twenty and expires with its
-- window; it is not worth a second statement.
```

### 5.1 The log line that proves the new session path

After one **successful** code sign-in (step 1 → enter the real code), open
**Dashboard → Edge Functions → verify-otp → Logs** (or
`npx --yes supabase@2 functions logs verify-otp --project-ref "$REF"`).

**The check:** the log must **not** contain

```
session minted with the legacy account password
```

and must **not** contain `generateLink failed`. Those two lines are the only
things that path logs, so their absence after a `200` means the session was
minted from the one-time link — the new way, which is what keeps the code working
after a person sets a password. If the legacy line appears, the fallback ran: code
sign-in still works tonight, but it will break for anyone who chooses a password.
Tell me and I will fix it before anyone is asked to set one.

---

## 6. Rollback, step by step

The whole change is additive, which makes rollback unusually clean: **the
migration can stay applied through every rollback below.** The old functions
never call `login_guard_*`, never read `otp_login_enabled`, and never touch
`password_set_at`; the new column is NULL and ignored. Nothing has to be dropped.

| After step | What breaks | Rollback | State afterwards |
|---|---|---|---|
| 1 (migration only) | nothing | do nothing, or `drop` the five functions + `login_guard` + the column | Old app and old functions run exactly as before. |
| 2 (functions, before app) | **OTP login is down**: old app cannot type 6 digits | redeploy the previous `request-otp` and `verify-otp` from `main` **as a pair** | Back to 4-digit codes and no lockout. The lockout hole from the review is open again — treat as a stopgap of hours, not days. |
| 3 (app shipped, functions new) | — this is the target state | redeploy old app build **and** old functions as a pair | Same as above. |
| 4 (admin panel) | nothing on its own | redeploy the previous admin build | The switch page disappears; the setting row stays and is harmless. |

**The one state to never leave behind:** new functions + old app, or new app +
old functions. Both are the "code length disagreement" and both break OTP login.
If you have to stop halfway, stop with **old functions + old app**.

Restoring a previous function (the CLI has no version rollback):

```bash
git checkout main -- supabase/functions/request-otp supabase/functions/verify-otp
npx --yes supabase@2 functions deploy request-otp --project-ref "$REF"
npx --yes supabase@2 functions deploy verify-otp  --project-ref "$REF"
```

Old app builds: keep the previous web bundle and the previous APK/AAB until this
is signed off — that is the fastest rollback there is.

---

## 7. What to tell the owner, in one line each

- **A 4-digit code in flight:** «أي كود اتبعت قبل التحديث أربعة أرقام، والتحقق الجديد بيقبل ستة بس، فالكود ده بيموت مع النشر — اللي مستني يدوس "إعادة إرسال الكود" ويجيله كود ستة أرقام.»
- **The switch:** «المفتاح الجديد في صفحة أكواد الدخول بيشيل الكود من شاشة الدخول ويقفل المسار من الخادم كمان، والصفحة بتقولك كام حساب لسه مالكش كلمة مرور قبل ما تقفله.»
- **The lockout:** «بعد ٥ محاولات غلط على الرقم الواحد، الدخول بيتقفل ربع ساعة، والشاشة بتقول للواحد يستنى قد إيه. الكود بيفضل شغال في نفس الوقت.»
- **If something is wrong:** stop at the failing step, roll back per §6, and send me the exact response body from the step that failed.
