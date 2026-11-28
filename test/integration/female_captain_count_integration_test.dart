@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/live_backend.dart';

/// G4 / DEBT-033 — «سائقات فقط» needs a number *before* the ride exists.
///
/// The assertion is deliberately «at least one», not «exactly one»: the count is
/// a live fleet view, and pinning it to the seeded captain would turn a second
/// online captain into a test failure. What must hold is the relation the banner
/// relies on — the female-only count can never exceed the unrestricted count,
/// and a captain who is online, verified and female-verified must be counted by
/// both.
///
/// The setup writes the captain's own profile with the captain's own session,
/// which is exactly how the app marks a driver online; teardown restores the
/// seeded offline state so the staging fleet is unchanged afterwards.
void main() {
  final bool live = liveEnabled;
  late SupabaseClient captainClient;
  late String captainId;
  late SupabaseClient anonClient;

  const double lat = 30.0444; // القاهرة — the seeded captain home point.
  const double lng = 31.2357;

  setUpAll(() async {
    if (!live) return;
    await ensureSupabase();
    final User captain = await signInTestUser(captainEmail);
    captainId = captain.id;
    captainClient = Supabase.instance.client;
    await captainClient.from('captain_profiles').update(<String, dynamic>{
      'is_online': true,
      'active': true,
      'docs_verified': true,
      'current_lat': lat,
      'current_lng': lng,
    }).eq('user_id', captainId);
    // Anonymous the way the booking screen is before sign-in.
    final User rider = await signInTestUser(riderEmail);
    expect(rider.id, isNotEmpty);
    anonClient = Supabase.instance.client;
  });

  tearDownAll(() async {
    if (!live) return;
    await captainClient.from('captain_profiles').update(<String, dynamic>{
      'is_online': false,
      'active': false,
      'docs_verified': false,
      'current_lat': null,
      'current_lng': null,
    }).eq('user_id', captainId);
    await signOutTestUser();
  });

  Future<int> count({required bool femaleOnly, double atLat = lat, double atLng = lng}) async {
    final dynamic result = await anonClient.rpc<int>(
      'count_eligible_captains',
      params: <String, dynamic>{
        'p_lat': atLat,
        'p_lng': atLng,
        'p_female_only': femaleOnly,
      },
    );
    return result as int;
  }

  test(
    'a female-verified captain online at the pickup point is counted',
    () async {
      expect(await count(femaleOnly: true), greaterThanOrEqualTo(1));
    },
    skip: live ? null : liveSkip,
  );

  test(
    'the unrestricted count is never smaller than the female-only count',
    () async {
      final int all = await count(femaleOnly: false);
      final int women = await count(femaleOnly: true);
      expect(all, greaterThanOrEqualTo(women));
    },
    skip: live ? null : liveSkip,
  );

  test(
    'the radius is honoured: nobody is counted from another city',
    () async {
      // الإسكندرية, ~180 km away — outside the default 5 km radius.
      expect(await count(femaleOnly: true, atLat: 31.2001, atLng: 29.9187), 0);
    },
    skip: live ? null : liveSkip,
  );
}
