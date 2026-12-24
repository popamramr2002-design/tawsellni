import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The mirror between a trip and the kitchen order, asserted on the SQL itself.
///
/// There is no Postgres in this project's test environment, so the contract is
/// checked where it is written — the same approach as `kitchen_rls_test.dart`.
/// Every assertion below is one that would otherwise fail silently and be found
/// by a cook reading «في الطريق» on an order that was delivered an hour ago.
void main() {
  final String sql = File(
    'supabase/migrations/20270165_kitchen_order_follows_trip.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  /// The body of the trigger function, so an assertion about "what the trigger
  /// does" cannot accidentally match a line of the header comment.
  final String body = sql.substring(sql.indexOf(r'as $$'));

  test('the file is named where the replay reads', () {
    // The replay reads replay_order.txt, not the directory: a migration nobody
    // names is a migration nobody applies, and it fails silently.
    expect(replay, contains('20270165_kitchen_order_follows_trip.sql'));
  });

  test('it fires on the three columns a captain actually changes', () {
    expect(
      sql,
      contains('after insert or update of arrived_at, started_at, completed_at'),
    );
    expect(sql, contains('on public.trips'));
    expect(sql, contains('for each row'));
  });

  test('a ride or a parcel is left untouched', () {
    // The same trips table carries every service. A trip with no kitchen order
    // for its request must come back exactly as it went in.
    expect(body, contains('where request_id = new.request_id'));
    expect(body, contains('if not found then'));
    expect(body, contains('return new;'));
  });

  test('arriving at the kitchen is not the food leaving it', () {
    // The negative that holds the rule: `arrived_at` alone must not move the
    // order. A customer told «في الطريق» while the food is still on the counter
    // starts watching the street for nothing.
    expect(body, isNot(contains("new.arrived_at is not null then 'on_the_way'")));
    expect(body, contains("when new.started_at is not null then 'on_the_way'"));
    expect(body, contains("when new.completed_at is not null then 'delivered'"));
  });

  test('it only writes states the transition table already permits', () {
    expect(
      body,
      contains(
        "v_target = 'on_the_way' and v_status in ('dispatching', 'dispatch_stalled')",
      ),
    );
    expect(
      body,
      contains(
        "v_target = 'delivered'  and v_status in ('dispatching', 'dispatch_stalled', 'on_the_way')",
      ),
    );
  });

  test('forward only: a delivered order never goes back', () {
    // 'delivered' is absent from every `v_status in (...)` list that could move
    // it back, and the update is guarded on the status that was read.
    expect(body, contains('and status = v_status'));
    final Iterable<String> back = body
        .split('\n')
        .where((String line) => line.contains('v_status in'))
        .where((String line) => line.contains("'delivered'") && line.contains("'on_the_way'") && line.contains("v_target = 'on_the_way'"));
    expect(back, isEmpty, reason: back.join('\n'));
  });

  test('it never raises: a delivery must not fail because a status could not move', () {
    final Iterable<String> raises = body
        .split('\n')
        .where((String line) => line.trimLeft().startsWith('raise '));
    expect(raises, isEmpty, reason: raises.join('\n'));
    // And the update itself is wrapped, so even a constraint refuses quietly.
    expect(body, contains('exception when others then'));
  });

  test('it is definer, with search_path pinned, and not callable by a client', () {
    expect(sql, contains('security definer'));
    expect(sql, contains('set search_path = public, pg_temp'));
    expect(
      sql,
      contains(
        'revoke all on function public.kitchen_order_follow_trip() from public, anon, authenticated;',
      ),
    );
  });

  test('the trigger is dropped before it is created', () {
    // A migration that only creates fails on its second run, and a failed
    // migration is a stopped deploy.
    expect(sql, contains('drop trigger if exists trg_kitchen_order_follow_trip on public.trips'));
  });
}
