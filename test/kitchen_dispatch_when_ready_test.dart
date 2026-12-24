import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The dispatch moment, asserted on the SQL itself.
///
/// Three versions of this file have now existed, and this test has to hold the
/// line between all three:
///
///   * `20270136` dispatched on **insert**, so every order was dispatched at
///     checkout: her accept and ready buttons never rendered and a captain could
///     be sent to a cold kitchen.
///   * the first cut of `20270169` moved that to `preparing`, the moment she
///     starts cooking — which made «جاهز — ابعت كابتن» unreachable, because the
///     order was already `dispatching` before anything could read it.
///   * this version removes the trigger entirely: her press is the moment, and
///     what covers the orders nobody moves is a person, not a trigger.
///
/// The owner chose it for a reason that is not in any of the code: cooking here
/// can take more than an hour, and a captain may already be near the customer.
void main() {
  final String sql = File(
    'supabase/migrations/20270169_kitchen_dispatch_when_ready.sql',
  ).readAsStringSync();
  final String old = File(
    'supabase/migrations/20270136_kitchen_dispatch_on_order.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  test('the file is named where the replay reads', () {
    expect(replay, contains('20270169_kitchen_dispatch_when_ready.sql'));
  });

  test('no dispatch trigger survives, on insert or on preparing', () {
    // Both are removed by name, because both were created under the same name.
    expect(sql, contains('drop trigger if exists trg_kitchen_order_dispatch on public.kitchen_orders;'));
    expect(sql, contains('drop function if exists public.trg_kitchen_order_dispatch();'));
    // And nothing puts one back. This is the assertion the previous version had
    // backwards: it required the trigger, and the trigger was the bug.
    expect(sql, isNot(contains('create trigger trg_kitchen_order_dispatch')));
    expect(sql, isNot(contains('after insert on public.kitchen_orders')));
    expect(sql, isNot(contains("when (new.status = 'preparing'")));
  });

  test('her press is the only path, and the RPC keeps every guard', () {
    // The button calls `dispatch_kitchen_order`, so the guards must all be there:
    // each one is a refusal she can read instead of a silent no.
    for (final String guard in <String>[
      "if v_order.request_id is not null then",
      "if v_order.status not in ('pending', 'accepted', 'preparing') then",
      "if v_order.delivery_fee is null or v_order.delivery_fee <= 0 then",
      'if not found or v_pickup.lat is null or v_pickup.lng is null then',
      "if v_service_type is null then",
    ]) {
      expect(sql, contains(guard), reason: guard);
    }
  });

  test('the original failure is still covered: no order sits invisible', () {
    // 20270136 exists because two orders had no request and nobody was told.
    expect(old, contains('sat pending with request_id null'));
    expect(sql, contains('notify_kitchen_orders_awaiting_acceptance'));
    expect(sql, contains("where o.status in ('pending', 'accepted')"));
    expect(sql, contains('o.request_id is null'));
  });

  test('the state the trigger used to cover now has its own sweep', () {
    // `preparing` with no request: the order she started cooking and never sent a
    // captain for. 20270170 cannot see it — that sweep requires a request_id.
    expect(sql, contains('notify_kitchen_orders_never_dispatched'));
    expect(sql, contains("where o.status = 'preparing'"));
    expect(sql, contains("n.payload->>'kind' = 'kitchen_order_never_dispatched'"));
    expect(sql, contains('kitchen-order-never-dispatched'));
  });

  test('both windows are settings, not constants', () {
    // A deadline is the operator's to tune. Two sweeps, one knob each, read from
    // the table rather than written into the migration.
    expect(sql, contains("key = 'kitchen_prep_minutes'"));
    // The dispatch timeout is read through the helper 20270108 ships, because the
    // row is {"minutes": 5} and a bare jsonb-to-integer cast raises on an object.
    expect(sql, contains('public.kitchen_dispatch_timeout_minutes()'));
    // No bare cast survives in code: the only mentions are the comments that say
    // why not, and a cast in code would raise every minute the sweep ran.
    final int mentions = RegExp('value::integer').allMatches(sql).length;
    final int comments = RegExp('--.*value::integer').allMatches(sql).length;
    expect(mentions, comments, reason: 'a bare cast outside a comment raises at run time');
    // Each sweep measures its own window, from its own row: `v_window` for the
    // order nobody accepted, `v_minutes` for the order nobody dispatched.
    expect(sql, contains('make_interval(mins => v_window)'));
    expect(sql, contains('make_interval(mins => v_minutes)'));
    // The five minutes is a default beside the lookup, not the interval itself.
    expect(sql, isNot(contains('make_interval(mins => 5)')));
  });

  test('neither sweep dispatches a captain', () {
    // A notification that quietly dispatched would be the trigger again, with
    // worse timing and no one to blame.
    for (final String fn in <String>[
      'notify_kitchen_orders_awaiting_acceptance',
      'notify_kitchen_orders_never_dispatched',
    ]) {
      final String body = sql.substring(sql.indexOf('create or replace function public.$fn'));
      expect(body, isNot(contains('dispatch_kitchen_order_internal')), reason: fn);
    }
  });

  test('both pins are written on the request at dispatch', () {
    expect(sql, contains('drop_lat, drop_lng, drop_address, notes'));
    expect(sql, contains("v_order.address->>'lat'"));
    expect(sql, contains("v_order.address->>'lng'"));
    // A hand-typed address must not raise.
    expect(sql, contains('exception when others then'));
  });
}
