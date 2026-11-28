# Alpha readiness report — Part J

**Date:** 2026-11-28 · **Branch:** `freebuff/908b035e4d8a2a59b692d4ab`
(uncommitted, as requested) · **Scope:** Phase 12 Part J (J1–J8).

## 1. Automated checks (measured here)

| check | result |
|---|---|
| `flutter analyze` | **No issues found** (7.5 s) |
| `flutter test` | **1000 passed**, 7 skipped, **0 failed** (2 min 4 s) |
| Golden baselines | **17 files**, all passing (14 existing + 3 new for the captain screens) |
| `npm run typecheck` (admin) | **passes** (`tsc --noEmit`, includes the new 2FA alias page) |
| `flutter build web` | ⬜ not run in this round |
| `npm run build` (admin) | ⬜ not run (typecheck only) |
| `flutter build apk` | ⬜ **impossible here** — no Android SDK in the VM |

Test count: **967 → 1000** (+33). The 3 four-tab shell tests that asserted the
Rider/Captain bottom bar were replaced by 2 that assert what is left (Parent and
Admin placeholders) and 1 changed meaning; nothing was deleted without a
replacement assertion.

## 2. What Part J changed

| item | state |
|---|---|
| J1 Rider bottom nav | **removed** — `RiderShell` and `app_shell.dart` deleted; `/home`, `/deliveries`, `/guide`, `/news`, `/captain-mode`, `/more` are plain routes; every screen owns its drawer |
| J1 Captain bottom nav | **removed** — `CaptainShell` deleted with it |
| J2 `CaptainDrawer` | **added** — header (name, rating, online switch), 3 groups, language row, logout with confirmation |
| J2 `ServiceScaffold(isCaptain:)` | **added** — switches drawer *and* drawer-button key (`captain-drawer-btn-<id>`), rider key unchanged (`drawer-btn-<id>`) |
| J2 captain screens | **7** — dashboard (existing, re-hosted), ride requests, ship requests, school trips, earnings, trips history, notifications |
| J2 routes | `/captain` → redirect → `/captain/dashboard`; seven new paths; `/captain/ride` → `/captain/ride-requests`; `/captain/ship` → `/captain/ship-requests` |
| J3 vehicle catalog | `docs/VEHICLE_CATALOG.md` + `ARCHITECTURE §11`; 5 vehicles, no migration |
| J6 admin 2FA | already shipped in Part F (0046/0047 + `/security`); verified, deep-linked at `/settings/security/2fa`, 6 contract tests added |
| J7 backup/DR | `docs/BACKUP_DR.md` existed; `scripts/backup.sh` added (dump → gzip → verify → rotate) |
| J4/J5 user actions | `docs/ALPHA_BUILD.md`, `docs/STAGING_SETUP.md` |
| i18n | +51 ARB keys per language (255 → 306), fallback map regenerated |

### Grep results (J1.3)

| pattern | before | after |
|---|---|---|
| `BottomNavigationBar` in `lib/` | 0 | **0** |
| `StatefulShellRoute.indexedStack` | 6 | **2** (Parent, Admin placeholders only) |
| `NavigationBar(` in `lib/` | 2 shells | **1** widget, inside the Parent/Admin scaffold (DEBT-061) |

## 3. Manual checks (user-reported, not run here)

| item | state |
|---|---|
| APK built (`--split-per-abi`) | ⬜ |
| 20 screens × 3 states | ⬜ |
| 3–5 devices | ⬜ |
| k6 at 5,000 concurrent | ⬜ |
| Backup restore test (DEBT-044) | ⬜ |

## 4. DEBT status

- **Entries:** 61 (55 before Part J).
- **Closed:** none. Part J was a navigation and documentation pass; the entries it
  touched needed new exit conditions, not a claim of closure.
- **Updated:** DEBT-055 — `RiderHomeScreen` stays for one more release; its five
  goldens and the RTL mirroring test are the only coverage of that layout.
- **Added:** DEBT-057 (CaptainHomeScreen unrouted), DEBT-058 (no captain
  shipment feed), DEBT-059 (`trips` has no `service_type_id`), DEBT-060 (no
  mark-notification-read RPC), DEBT-061 (Parent/Admin still use a bottom bar).
- **Unchanged and blocking alpha:** DEBT-044 (no measured restore), DEBT-046
  (session issuance is password-only; 2FA protects admin *data*).

## 5. Risks

1. **Two screens are honest empties.** `/captain/ship-requests` and (partly)
   `/captain/trips-history` show empty states because the backend has no captain
   shipment feed and no service type on trips (DEBT-058/059). A tester may read
   that as "shipping is broken"; the copy says otherwise.
2. **2FA does not gate sign-in.** A stolen password still gets a session; it does
   not get admin data (DEBT-046). Closing that needs a deployed Edge Function.
3. **No APK, no device, no click-through.** Every UI claim in this report is a
   widget test, a golden or a type check — not a person tapping a screen.
4. **Pro plan is still a launch precondition.** No daily backups and no PITR on
   Free, and `pg_cron` is not installed (see `BACKUP_DR.md`).

## 6. Recommendation

**Ready for a limited alpha, with conditions:**

- [x] navigation is one pattern (drawer) per role, no bottom bar for Rider or
      Captain,
- [x] `flutter analyze` + `flutter test` clean, 17 goldens,
- [ ] build the APK and run the 20-screen pass on 3–5 devices
      (`ALPHA_BUILD.md`, `MANUAL_UI_TEST.md`) — **required before handing it to
      a tester**,
- [ ] run the k6 pass on staging (`STAGING_SETUP.md`) — required before
      announcing the alpha publicly,
- [ ] execute one restore into staging and record the duration (DEBT-044).

If the three boxes above are not done, the honest label is **"demo-ready, not
alpha-ready"**.
