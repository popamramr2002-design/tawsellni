# Alpha build & manual test guide

**This is a user action, not something the agent can run.** The build machine in
the cloud VM has the Flutter SDK but **no Android SDK**, so `flutter build apk`
cannot run there. Everything below happens on a machine with
`flutter doctor` fully green for Android.

## 1. Build the APKs

```bash
flutter pub get
flutter build apk --release --split-per-abi
```

Output (one file per ABI, ~60 % smaller than a fat APK):

```
build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
build/app/outputs/flutter-apk/app-x86_64-release.apk
```

Install the **arm64** build on a normal modern phone; `armeabi-v7a` is for old
32-bit devices only.

Before handing the APK out, run once with the real backend configured:

```bash
flutter build apk --release --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…
```

A demo build (no keys) shows the seed data from `DemoStore`; it is useful for a
UI walkthrough but proves nothing about the backend.

## 2. Install on 3–5 devices

| device | why |
|---|---|
| small phone (≤ 5.5", 360 × 640) | the layouts the goldens use |
| large phone (≥ 6.7") | the drawer and the two-column grid |
| Android 10 (API 29) — the minimum | permission dialogs, notification channels |
| one device with Arabic numerals disabled | the `arabicNumerals` switch |
| one captain account + one rider account | role-specific chrome |

Minimum supported version is Android 10 (API 29). Anything older is out of scope
for alpha.

## 3. Manual UI test (20 screens × 3 states)

Use [`MANUAL_UI_TEST.md`](MANUAL_UI_TEST.md) as the checklist. For every screen
record the three states that actually exist:

1. **loading** — the skeleton/progress state,
2. **empty** — no data (a fresh account, an offline captain),
3. **error** — airplane mode on, then retry.

Mark ✅ / ❌ per screen, screenshot each ❌, and file the bug as
`title · steps · expected · actual` — the same shape as a GitHub issue.

Acceptance for alpha:

- **18/20 screens** pass in all three states,
- **no crash** in a 30-minute session,
- **no P0** (blocking) bug open.

## 4. Collect feedback

- 10 users × 3 days, one 5-question Google Form after day 1.
- Questions: what did you try to do, where did you get stuck, what was slow,
  what did you not trust, would you use it next week.
- Keep the APK install link and the form link in the same message, otherwise
  half the testers never fill it.

## What this guide does **not** cover

- Play Store upload (needs signing keys and a store listing),
- iOS (needs a Mac and an Apple developer account),
- load testing — see [`STAGING_SETUP.md`](STAGING_SETUP.md).
