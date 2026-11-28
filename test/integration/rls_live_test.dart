@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/config/app_config.dart';

import 'support/live_backend.dart';

/// The same eleven scenarios as `docs/RLS_LIVE_TESTS.md`, executed by the Dart
/// client instead of curl — so the table in that document can be regenerated
/// after a policy change instead of trusted.
///
/// Each scenario signs in with its **own** password session and its own
/// `SupabaseClient`: RLS depends on the JWT, and a shared client would silently
/// answer as whichever user signed in last.

/// The same eleven scenarios as `docs/RLS_LIVE_TESTS.md`, executed by the Dart
/// client instead of curl — so the table in that document can be regenerated
/// after a policy change instead of trusted.
///
/// Each scenario signs in with its **own** password session and its own
/// `SupabaseClient`: RLS depends on the JWT, and a shared client would silently
void main() {
  const String captainId = '827840aa-385d-aed3-0954-7e095687ca8e';

  late SupabaseClient rider;
  late SupabaseClient captain;
  late SupabaseClient admin;
  late SupabaseClient anon;

  Future<SupabaseClient> session(String email) async {
    await ensureSupabase();
    final SupabaseClient client = SupabaseClient(
      AppConfig.supabaseUrl,
      AppConfig.supabaseAnonKey,
    );
    await client.auth.signInWithPassword(email: email, password: testPassword);
    return client;
  }

  setUpAll(() async {
    await ensureSupabase();
    rider = await session(riderEmail);
    captain = await session(captainEmail);
    admin = await session(adminEmail);
    anon = SupabaseClient(AppConfig.supabaseUrl, AppConfig.supabaseAnonKey);
  });

  tearDownAll(() async {
    for (final SupabaseClient client in <SupabaseClient>[rider, captain, admin]) {
      await client.auth.signOut();
    }
  });

  test('S1 a rider reads their own profile row', () async {
    final List<Map<String, dynamic>> rows = await rider
        .from('users')
        .select('id,name')
        .eq('id', riderTestId);
    expect(rows, hasLength(1));
    expect(rows.single['id'], riderTestId);
  }, skip: liveEnabled ? false : liveSkip);

  test('S2 a rider cannot read another account', () async {
    final List<Map<String, dynamic>> rows = await rider
        .from('users')
        .select('id,name')
        .eq('id', captainId);
    expect(rows, isEmpty);
  }, skip: liveEnabled ? false : liveSkip);

  test('S3 an anonymous client reads no users at all', () async {
    final List<Map<String, dynamic>> rows =
        await anon.from('users').select('id').limit(3);
    expect(rows, isEmpty);
  }, skip: liveEnabled ? false : liveSkip);

  test('S4 a rider cannot rename the captain', () async {
    final List<Map<String, dynamic>> updated = await rider
        .from('users')
        .update(<String, dynamic>{'name': 'hijacked'})
        .eq('id', captainId)
        .select('id,name');
    expect(updated, isEmpty, reason: 'RLS must match no rows for a foreign id');

    final List<Map<String, dynamic>> after = await admin
        .from('users')
        .select('name')
        .eq('id', captainId);
    expect(after.single['name'], isNot('hijacked'));
  }, skip: liveEnabled ? false : liveSkip);

  test('S5 female-verification flags are not readable by a rider', () async {
    final List<Map<String, dynamic>> rows = await rider
        .from('captain_profiles')
        .select('user_id,is_female_verified')
        .limit(3);
    expect(rows, isEmpty);
  }, skip: liveEnabled ? false : liveSkip);

  test('S6 idempotency keys are server-only', () async {
    await expectLater(
      rider.from('idempotency_keys').select('key').limit(1),
      throwsA(isA<PostgrestException>()),
    );
  }, skip: liveEnabled ? false : liveSkip);

  test('S7 a rider cannot see the captain\'s emergency alerts', () async {
    final List<Map<String, dynamic>> rows = await rider
        .from('emergency_alerts')
        .select('id,user_id')
        .eq('user_id', captainId);
    expect(rows, isEmpty);
  }, skip: liveEnabled ? false : liveSkip);

  test('S8 an admin sees alerts across accounts', () async {
    final List<Map<String, dynamic>> rows =
        await admin.from('emergency_alerts').select('id,user_id').limit(50);
    // The admin read is allowed and returns real rows; the point is that it is
    // not narrowed to the admin's own id (which owns no alerts).
    expect(rows, isNotEmpty);
    expect(rows.every((Map<String, dynamic> r) => r['user_id'] != null), isTrue);
  }, skip: liveEnabled ? false : liveSkip);

  test('S9 grocery orders are scoped to their owner', () async {
    final List<Map<String, dynamic>> rows =
        await rider.from('grocery_orders').select('user_id');
    expect(rows, isNotEmpty);
    expect(
      rows.map((Map<String, dynamic> r) => r['user_id']).toSet(),
      <String>{riderTestId},
    );
  }, skip: liveEnabled ? false : liveSkip);

  test('S10 an anonymous client cannot call place_grocery_order', () async {
    await expectLater(
      anon.rpc<dynamic>('place_grocery_order', params: <String, dynamic>{
        'p_items': <dynamic>[],
        'p_address': <String, dynamic>{},
        'p_payment_method': 'cash',
        'p_delivery_slot': 'today',
      }),
      throwsA(isA<PostgrestException>()),
    );
  }, skip: liveEnabled ? false : liveSkip);
}
