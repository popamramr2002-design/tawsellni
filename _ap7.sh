#!/bin/bash
set -e
cd /workspace/q5
printf '2026-12-26  20270329  20270329_fare_reads_the_class_row.sql                    create or replace, same signature: the body is byte-identical to the live production request_fare after normalising comments and whitespace, so applying it changed nothing. Probed live: inside_city returns scooter 55.00, tricycle 59.50, private 77.50, van 101.00, quarter_ton 103.00, half_ton 134.00 for 7 km / 20 min; intercity private 150.00 and van 200.00; freight, market, parcel and pickup keep the service price; no variant returns a fare for every service including kitchen_delivery\n' >> supabase/applied.txt
printf '2026-12-26  20270328  20270328_delivery_proof_switches.sql                 first application to production. app_settings gained delivery_photo_required and delivery_code_required (both true), user_safety_settings gained require_delivery_photo (true), and delivery_photo_required(uuid), delivery_code_required(uuid) and advance_trip(uuid,trip_status) were replaced. Probed in a rolled-back transaction with a synthetic trip: masters on and rider on give t/t; the admin master off gives f/f; master on with the rider off gives f/f; a caller who is not the trip captain gets t/t; an unknown trip gets t/t. advance_trip differs from production only in two statements - the photo and code questions now go through those functions\n' >> supabase/applied.txt
git add -A
for f in $(git diff --cached --name-only); do
  wt=$(git hash-object "$f"); ix=$(git rev-parse ":$f")
  if [ "$wt" != "$ix" ]; then echo "forcing $f"; git rm --cached -q "$f"; git add "$f"; fi
done
git diff --cached --stat | tail -8
