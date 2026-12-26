# The theme he picks belongs to his account

On 25 Dec he changed the theme on his phone and the app answered:

> «تم تغيير السمة على هذا الجهاز، لكن لم نحفظها للحساب. تحقق من الاتصال.»

That sentence was true. The write really had failed — and not because of his
connection. He was on 4G.

## What was wrong

The picker wrote its choice into `app_settings` (key = `theme`), the row the
admin panel publishes for **everybody**. That row is readable by everyone and
writable by nobody but an admin:

- `0012` created `"admins write app settings"` — `for all using (is_admin()) with
  check (is_admin())`;
- `20270103` replaced it with `app_settings_admin_write` — the same rule;
- `20270248` added production's own `app_settings_public_write` —
  `for all to anon, authenticated using (false) with check (false)`.

So every tap by a rider or a captain was refused by row level security. Measured
against the live project on 25 Dec, not read from the files:

```
POST https://myptlgscewojxsisulwt.supabase.co/rest/v1/app_settings
Prefer: resolution=merge-duplicates
body: {"key":"theme","value":{"theme_id":"__probe__"}}

HTTP 401
{"code":"42501","message":"new row violates row-level security policy for table \"app_settings\""}
```

A signed-in rider gets the same refusal: the policy asks `is_admin()`, and a
rider is not an admin. It was never a connection problem, and no retry could
have made it land.

There was a second, quieter defect behind the first. Even if the write had
landed, nothing would have read it back as *his*: `ThemeSettings.applyRemote()`
reads the single published row, and there was no per-user read anywhere in the
app. And the device, having failed once, set `app_theme_local_only` and stopped
adopting the published theme at all — so that phone quietly stopped following the
panel's theme for good.

## What this change does

**The person's choice is a row of his own.** `20270303_user_appearance.sql` adds
`public.user_appearance` (one row per person: `theme_id`, `theme_mode`,
`updated_at`) with an owner-only policy for all four verbs, an admin read policy
for support, and no grant to `anon`. A guest has no row to write, which is why
the sentence above stays correct for a guest.

**`app_settings.theme` keeps its job**: the default a fresh install starts from.
One person picking موكا no longer repaints anybody else's app, which is the
second reason the write moved.

**Write and read are both fixed.**

- `ThemeSettings.saveToAccount(id, mode)` writes the signed-in person's row.
  `publish()` — the method that wrote the admin row — is gone, so no call site can
  write the published row again.
- `ThemeSettings.readOwn()` reads it back, and `main.dart` adopts it **after** the
  published default, so the account beats the default on every launch.
- A sign-in that happens after boot adopts the row too (`ref.listen` on
  `currentUserProvider`), which is what makes a fresh install come up in his
  theme the moment he signs in.
- The mode (light / dark / system) travels with the theme id: setting dark on one
  phone now means dark on the next one.
- A device still marked local-only from a failed save pushes its choice **once**
  at the next launch instead of being lost.

The toast text is untouched. It still says the choice stayed on the device when
it did — for a guest, or for a write that genuinely failed.

## How it is proven

**In the database, by a test that goes red if the rule is deleted**
(`supabase/tests/behaviour.sql`, ASSERTION 17):

- a person writes his own row as himself and it lands, once, and the upsert
  replaces it rather than adding a second;
- a second signed-in person reads **0** rows of it and rewrites **0** rows —
  loosen the policy to `true` and this half fails;
- a guest cannot write it;
- a rider still cannot write `app_settings` — reopen that row and one person's
  pick repaints everybody.

**In the app**: `flutter analyze` on the four changed files is clean, and the
migration parses under the same parser CI uses (`check_sql_parses.py`).

**On his phone, still to be walked after this build is live**: change the theme,
force close, reopen, and read the row back from the account — `select theme_id,
theme_mode from user_appearance where user_id = <his id>`. The row is what proves
it came from the account and not from the device.

## Shipping order

The app and the SQL can land in either order here: the app treats a missing table
as "no account choice yet" (`readOwn` returns null and the device keeps what it
has), so an app that arrives before the migration behaves exactly as it does
today. The migration alone changes nothing for anybody until a build writes a row.

The replay fingerprint will diff on the new table until production has it and the
baseline is refreshed.
