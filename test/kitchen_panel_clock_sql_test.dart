import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Her panel's clock, asserted on the SQL itself.
///
/// There is no Postgres in this project's test environment, so the contract is
/// checked where it is written: the same two functions the storefront reads,
/// still scoped to her, still with no street, and still degrading to the switch
/// on a database that has not run the file.
void main() {
  final String sql = File(
    'supabase/migrations/20270171_my_kitchens_clock.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();
  final String hours = File(
    'supabase/migrations/20270166_kitchen_hours.sql',
  ).readAsStringSync();

  test('the file is named where the replay reads, after the clock it needs', () {
    expect(replay, contains('20270171_my_kitchens_clock.sql'));
    // 20270166 creates both functions this file calls.
    expect(hours, contains('function public.kitchen_open_now'));
    expect(hours, contains('function public.kitchen_opens_next_at'));
    expect(
      replay.indexOf('20270166_kitchen_hours.sql'),
      lessThan(replay.indexOf('20270171_my_kitchens_clock.sql')),
    );
  });

  test('there is one definition of open, and this file does not add a second', () {
    // The columns come from the storefront's own functions; no hours arithmetic
    // is repeated here, so the two screens cannot disagree.
    expect(sql, contains('public.kitchen_open_now(k.id)'));
    expect(sql, contains('public.kitchen_opens_next_at(k.id)'));
    expect(sql, isNot(contains('kitchen_hours')));
  });

  test('the return type grows, so the function is dropped and recreated', () {
    // `create or replace` cannot change a returns-table shape; a silent failure
    // here would leave the panel reading columns that never arrive.
    expect(sql, contains('drop function if exists public.my_kitchens();'));
    expect(sql, contains('create function public.my_kitchens()'));
    expect(sql, contains('is_open_now boolean'));
    expect(sql, contains('opens_next_at timestamptz'));
  });

  test('a dropped function takes its grants with it, so they are reissued', () {
    expect(sql, contains('revoke all on function public.my_kitchens() from public, anon;'));
    expect(sql, contains('grant execute on function public.my_kitchens() to authenticated;'));
  });

  test('still scoped to her, and still no street', () {
    // The function body only: the comments above it talk about the street on
    // purpose, and an assertion over the whole file would pass or fail on prose.
    final String body = sql.substring(sql.indexOf(r'as $$'), sql.indexOf(r'$$;'));
    expect(body, contains('where m.user_id = auth.uid()'));
    expect(sql, contains('security definer'));
    // The pickup point lives in `kitchen_pickup`, which has no policy for a
    // cook: this model must not start carrying it.
    expect(body, isNot(contains('street')));
    expect(body, isNot(contains('pickup')));
  });
}
