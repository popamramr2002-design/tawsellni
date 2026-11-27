import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F0.2 / DEBT-033 — the database rule for «سائقات فقط».
///
/// There is no local Postgres in this repository, so the suite verifies the SQL
/// contract (what the function must contain and must not contain) and the
/// documented live measurement in `supabase/verify_0043.sql`. The four
/// behavioural cases were executed on the project on 2026-11-26:
/// male→rejected, female→accepted, preference off→male accepted, docs gate
/// still first.
String sqlOf(String file) => File('supabase/migrations/$file')
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

void main() {
  final String sql = sqlOf('0043_female_driver_enforce.sql');
  final String verify = File('supabase/verify_0043.sql').readAsStringSync();

  test('the migration keeps the trips contract and removes the stub overload', () {
    expect(File('supabase/migrations/0043_female_driver_enforce.sql').existsSync(), isTrue);
    expect(sql, contains('drop function if exists public.captain_accept_request(uuid)'));
    expect(
      sql,
      contains('create or replace function captain_accept_request(p_request_id uuid, p_price numeric default null) returns trips'),
    );
    expect(sql, contains('security definer'));
    expect(sql, contains('grant execute on function captain_accept_request(uuid, numeric) to authenticated'));
    expect(sql, isNot(contains('to anon')));
  });

  test('the female check runs after the lock and before any write', () {
    expect(sql, contains('select * into v_request from requests where id = p_request_id for update'));
    expect(sql, contains('select female_driver_only into v_female_only from user_safety_settings where user_id = v_request.rider_id'));
    expect(sql, contains('if coalesce(v_female_only, false) and not coalesce(v_captain_is_female, false) then'));
    expect(sql, contains("raise exception 'female_driver_required'"));
    // The order matters: acceptance writes must come after the rejection.
    expect(
      sql.indexOf("raise exception 'female_driver_required'"),
      lessThan(sql.indexOf("update requests set status = 'accepted'")),
    );
    expect(sql, contains('is_female_verified'));
  });

  test('the verify script checks the single overload and the branch', () {
    expect(verify, contains("'captain_accept_request: exactly one overload'"));
    expect(verify, contains("'captain_accept_request: female_driver_required branch'"));
    expect(verify, contains('female_driver_only'));
  });
}
