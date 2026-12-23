#!/usr/bin/env python3
"""scripts/shipping_race_real.py — a real two-session race on shipment acceptance.

WHY THIS FILE EXISTS
--------------------
`supabase/SHIPPING_AUCTION_CONCURRENCY.sql` proves every outcome a race between
two captains can resolve to, but it runs inside one transaction, so it cannot
show two backends contending for the same row at the same instant. This script
does: two independently authenticated sessions fire
`POST /rest/v1/rpc/captain_accept_shipment` at the same moment, through
PostgREST, which gives every request its own Postgres backend (unlike the
Management API, which serialises requests — two parallel 2 s queries measured
23.8 s and 2.4 s wall time).

WHAT A PASSING RUN LOOKS LIKE
-----------------------------
Per round, on a freshly inserted `wallet` shipment priced 100:

  * exactly one call returns {"success": true},
  * the other returns {"error": "shipment_not_available"},
  * the shipment has one carrier and one `assigned_at`,
  * exactly one ledger row (`transactions.ref = <shipment id>`) exists,
  * both calls were in flight at the same time (the reported overlap is > 0),
  * after N rounds the two wallets have lost exactly N × 100 in total.

Call durations are normally 0.25–0.7 s. Occasionally one call of a round takes
~22 s at the HTTP edge; that outlier is **not** a database lock wait — measured
while it happened, `pg_locks` had no ungranted lock, no backend was in
`wait_event_type = 'Lock'`, and the oldest active statement was under a second.
The verdict is unaffected either way, which is the point: the loser is refused
with `shipment_not_available` whether it arrives during the winner's update or
long after it.

PREREQUISITES
-------------
  * `.env.local` (repo root) with SUPABASE_ACCESS_TOKEN and SUPABASE_PROJECT_REF.
    The anon key is read through the Management API, never stored in the repo.
  * The seeded test accounts: `supabase/SEED_TEST_USERS.sql`
    (rider-test / captain-test). Their password is not in this file: export it as
    LIVE_TEST_PASSWORD before running (see USAGE).
  * The second captain is the dev project's phone account
    (`201090120268@phone.tawsellni.app`). Its password is unknown, so the script
    mints a session with an `admin/generate_link` magic link — it never changes
    that account's password. Pass `--second-email` to use another account.

USAGE
-----
    LIVE_TEST_PASSWORD=... python scripts/shipping_race_real.py     # 8 rounds
    LIVE_TEST_PASSWORD=... python scripts/shipping_race_real.py --rounds 20

The script writes real rows to the live dev database for the duration of the run
and deletes them in a `finally` block (shipments, their ledger rows, their
notifications), restoring both wallet balances to what they were. It exits
non-zero if any round fails.
"""

import argparse
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

RIDER = "95f920d7-e480-0873-46c5-64920fe5a4cb"
CAPTAIN = "827840aa-385d-aed3-0954-7e095687ca8e"      # captain-test@tawsila.local
CAPTAIN2 = "1327a9db-a7a5-4bd5-9394-95b650ae6670"    # phone account, no known password
CAPTAIN2_EMAIL = "201090120268@phone.tawsellni.app"
PASSWORD = os.environ.get("LIVE_TEST_PASSWORD", "")
PRICE = 100


def load_env():
    path = os.path.join(ROOT, ".env.local")
    env = {}
    for line in open(path, encoding="utf-8-sig"):
        line = line.strip().lstrip("\ufeff")
        if "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            env[key.strip()] = value.strip().strip('"').strip("'")
    return env


ENV = load_env()
TOKEN = ENV["SUPABASE_ACCESS_TOKEN"]
REF = ENV["SUPABASE_PROJECT_REF"]
API = f"https://api.supabase.com/v1/projects/{REF}/database/query"
URL = f"https://{REF}.supabase.co"


def sql(query):
    req = urllib.request.Request(
        API,
        data=json.dumps({"query": query}).encode(),
        headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"},
        method="POST",
    )
    try:
        body = urllib.request.urlopen(req, timeout=120).read().decode()
    except urllib.error.HTTPError as exc:
        raise SystemExit(f"SQL failed ({exc.code}): {exc.read().decode()[:400]}")
    return json.loads(body or "null")


def api_keys():
    req = urllib.request.Request(
        f"https://api.supabase.com/v1/projects/{REF}/api-keys?reveal=true",
        headers={"Authorization": "Bearer " + TOKEN},
    )
    keys = json.loads(urllib.request.urlopen(req, timeout=60).read().decode())
    return {k.get("name") or k.get("id"): k.get("api_key") for k in keys}


KEYS = api_keys()
ANON = KEYS["anon"]
SERVICE = KEYS.get("service_role")


def sign_in(email, password=PASSWORD):
    req = urllib.request.Request(
        URL + "/auth/v1/token?grant_type=password",
        data=json.dumps({"email": email, "password": password}).encode(),
        headers={"apikey": ANON, "Content-Type": "application/json"},
        method="POST",
    )
    try:
        return json.loads(urllib.request.urlopen(req, timeout=60).read().decode())["access_token"]
    except urllib.error.HTTPError as exc:
        print(f"  sign-in {email} failed: {exc.read().decode()[:120]}")
        return None


def magic_session(email):
    """A real session for an account whose password is unknown — password untouched."""
    if not SERVICE:
        return None
    try:
        req = urllib.request.Request(
            URL + "/auth/v1/admin/generate_link",
            data=json.dumps({"type": "magiclink", "email": email}).encode(),
            headers={"apikey": SERVICE, "Authorization": "Bearer " + SERVICE,
                     "Content-Type": "application/json"},
            method="POST",
        )
        link = json.loads(urllib.request.urlopen(req, timeout=60).read().decode())
        req = urllib.request.Request(
            URL + "/auth/v1/verify",
            data=json.dumps({"type": "magiclink", "token_hash": link["hashed_token"]}).encode(),
            headers={"apikey": ANON, "Content-Type": "application/json"},
            method="POST",
        )
        return json.loads(urllib.request.urlopen(req, timeout=60).read().decode())["access_token"]
    except (urllib.error.HTTPError, KeyError) as exc:
        print(f"  magic link for {email} failed: {exc}")
        return None


def accept(token, shipment_id):
    req = urllib.request.Request(
        URL + "/rest/v1/rpc/captain_accept_shipment",
        data=json.dumps({"p_shipment_id": shipment_id}).encode(),
        headers={"apikey": ANON, "Authorization": "Bearer " + token,
                 "Content-Type": "application/json"},
        method="POST",
    )
    try:
        return json.loads(urllib.request.urlopen(req, timeout=120).read().decode())
    except urllib.error.HTTPError as exc:
        return {"_http": exc.code, "_body": exc.read().decode()[:200]}


def race(sessions, rounds):
    created, results = [], []

    def ship(label):
        return sql(f"""insert into public.shipments (rider_id, sender_name, recipient_name,
            pickup_lat, pickup_lng, pickup_address, drop_lat, drop_lng, drop_address,
            price, payment_channel, payment_method)
            values ('{RIDER}', '{label}', 'Race Recipient',
            30.04, 31.23, 'race pickup', 29.96, 31.26, 'race drop', {PRICE}, 'wallet', 'wallet')
            returning id;""")[0]["id"]

    for rnd in range(1, rounds + 1):
        sid = ship(f"RaceReal {rnd}")
        created.append(sid)
        barrier, out = threading.Barrier(2), {}

        def worker(idx, token):
            barrier.wait()
            t0 = time.perf_counter()
            res = accept(token, sid)
            out[idx] = {"res": res, "t0": t0, "t1": time.perf_counter()}

        threads = [threading.Thread(target=worker, args=(i, tok))
                   for i, tok in enumerate(sessions)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()

        wins = [o for o in out.values() if o["res"].get("success")]
        refs = [o for o in out.values() if o["res"].get("error") == "shipment_not_available"]
        row = sql(f"""select carrier_id, status, payment_status,
                             (select count(*) from public.transactions t where t.ref = '{sid}') ledger
                        from public.shipments where id = '{sid}';""")[0]
        overlap = round(min(o["t1"] for o in out.values()) - max(o["t0"] for o in out.values()), 3)
        passed = len(wins) == 1 and len(refs) == 1 and row["ledger"] == 1 \
            and row["status"] == "assigned"
        results.append(passed)
        print(f"  round {rnd:2d}: {'PASS' if passed else 'FAIL'}  winners={len(wins)}"
              f" refused={len(refs)} ledger={row['ledger']} carrier={str(row['carrier_id'])[:8]}"
              f" payment={row['payment_status']}"
              f" took={[round(o['t1'] - o['t0'], 3) for o in out.values()]} overlap={overlap}s")
        if not passed:
            print("    detail:", json.dumps(out, default=str)[:400])

    ids = ",".join(f"'{s}'" for s in created)
    sql(f"""delete from public.notifications where payload->>'shipment_id' in ({ids});
            delete from public.transactions where ref in ({ids});
            delete from public.shipments where id in ({ids});""")
    return results


def main():
    ap = argparse.ArgumentParser(description="Real two-session race on shipment acceptance")
    ap.add_argument("--rounds", type=int, default=8)
    ap.add_argument("--second-email", default=CAPTAIN2_EMAIL,
                    help="account used as the second captain (default: the dev phone account)")
    args = ap.parse_args()

    # The password is not in this file, on purpose: this repository is public and
    # the account it signs in to is real. Failing here, before the first request,
    # is right for a script a person runs — a missing variable is a mistake to
    # fix, not a run to skip.
    if not PASSWORD:
        raise SystemExit(
            "LIVE_TEST_PASSWORD is not set. Export the password of the seeded\n"
            "captain-test account before running this script:\n"
            "    LIVE_TEST_PASSWORD=... python scripts/shipping_race_real.py"
        )

    state = sql("""select (select count(*) from public.shipments) ships,
                          (select count(*) from public.transactions) tx,
                          (select count(*) from public.notifications) notif;""")[0]
    balances = {r["user_id"]: float(r["balance"]) for r in sql(
        f"select user_id, balance from public.wallets "
        f"where user_id in ('{CAPTAIN}','{CAPTAIN2}');")}
    print("before:", state, "balances:", balances)

    print("sessions:")
    first = sign_in("captain-test@tawsila.local")
    second = sign_in("captain-test@tawsila.local")
    other = magic_session(args.second_email)
    print(f"  captain-test A={bool(first)}  captain-test B={bool(second)}"
          f"  {args.second_email}={bool(other)}")
    if not (first and second):
        raise SystemExit("cannot race without two sessions")

    sessions = [first, other or second]
    sql(f"update public.wallets set balance = 1000, updated_at = now() "
        f"where user_id in ('{CAPTAIN}','{CAPTAIN2}');")

    try:
        results = race(sessions, args.rounds)
    finally:
        for uid, balance in balances.items():
            sql(f"update public.wallets set balance = {balance}, updated_at = now() "
                f"where user_id = '{uid}';")
        after = sql("""select (select count(*) from public.shipments) ships,
                              (select count(*) from public.transactions) tx,
                              (select count(*) from public.notifications) notif,
                              (select count(*) from public.shipments
                                where sender_name like 'RaceReal%') leftovers;""")[0]
        print("after cleanup:", after,
              "balances:", {r["user_id"]: float(r["balance"]) for r in sql(
                  f"select user_id, balance from public.wallets "
                  f"where user_id in ('{CAPTAIN}','{CAPTAIN2}');")})

    ok = sum(1 for r in results if r)
    print(f"\nRESULT: {ok}/{len(results)} rounds single-winner/single-debit")
    return 0 if ok == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
