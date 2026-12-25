# Does the record reproduce production?

Written 2026-12-25, from a real comparison rather than an estimate: the migrations
replayed into an empty PostgreSQL 17 (run 51709995131, 182 files, 0 failed) and
dumped with `scripts/schema_fingerprint.sql`, beside production dumped with the
same script.

Function bodies are compared after normalising whitespace and dropping
comment-only lines (see the comment in `scripts/schema_fingerprint.sql`). Before
that change this comparison reported 41 diverged functions; 29 of them were the
same code re-indented by the Supabase editor.

## Where it stands

- replay: 5,834 distinct objects
- production: 5,823 distinct objects
- in the replay only: 74
- in production only: 63

Most of the remainder is not drift at all. Grouped:

### Artifact: the PostGIS extension's own objects (about 50 lines)

`geometry_columns`, `geography_columns` and `spatial_ref_sys` are PostGIS's, and
they carry grants to `postgres` in the replay and to `supabase_admin` in
production because each database installs the extension as a different owner.
That is the shim, not the record. These are the only lines that belong in
`supabase/schema_fingerprint.baseline.txt` with a reason.

### Real: functions the record has and production does not (3)

- `grocery_delivery_fee()`
- `service_fee_for(p_service text, p_fallback numeric)`
- `validate_promo(p_code text, p_subtotal numeric, p_service text)`

A rebuild from this repository would have them; production does not. Any screen
that calls one gets "function not found". **This is the highest-risk item in this
file** — it is the same class as the five tables that were missing on 24 December,
in the opposite direction.

### Real: functions whose body differs (10)

`advance_trip`, `cancel_request`, `captain_accept_request`, `captain_collect_cod`,
`company_commission_rate`, `create_guest_request`, `get_public_settings`,
`place_grocery_order`, `rate_trip`, `rider_confirm_delivery`.

Each needs the same treatment the two on 25 December got: read production's body,
compare it with the record's, decide which one is correct, and write the decision
as a migration. They are not formatting differences — normalisation already
removed those.

### Real: policies that differ (9)

| policy | state |
|---|---|
| `offers.read offers` | differs — production uses `rider_owns_request()`, the record inlines an EXISTS |
| `trips.read trips` | differs — same substitution |
| `request_status_history.request_status_history_read` | differs |
| `school_subscriptions.guardians and captains read school seats` | differs |
| `user_notification_prefs.own notification prefs` | differs — production has a `with check` |
| `app_settings.app_settings_public_write` | production only |
| `delivery_agent_profiles.read own delivery agent profile` | production only |
| `delivery_codes.rider reads own delivery code` | production only |
| `app_settings_history.app_settings_history_public_read` | record only |

`20270197` already pinned the eight `requests` policies, because two of the
record's three were holes rather than differences of style.

### Real: grants (small)

`kitchens :: anon SELECT` and `kitchens :: authenticated SELECT` exist in
production and not in the record; `kitchen_links` and `user_addresses` carry
grants in the record that production does not have.

## What to do, in order

1. Apply or capture the three missing functions (they are broken calls today).
2. Reconcile the ten function bodies, one migration per decision, from
   production's own definition when production is right.
3. Reconcile the nine policies, capturing production's where it is the safer
   version — as `20270197` did.
4. Reconcile the grants.
5. Only then refresh `supabase/schema_fingerprint.expected.txt` from production
   and regenerate `baseline.txt` from one replay, with the PostGIS lines and
   nothing else in it. The gate's first colour is then green, and every line it
   ever goes red on afterwards is a real one.

Until step 5, the replay job compares against the 23 December snapshot and its
verdict means very little. That is stated in
`supabase/schema_fingerprint.provenance.txt`.
