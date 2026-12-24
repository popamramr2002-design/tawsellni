import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The dispatch moment, asserted on the SQL itself.
///
/// The failure this file guards against is the one that was live tonight: an
/// order dispatched at checkout, so the cook's accept and ready buttons never
/// rendered and a captain could be sent to a cold kitchen. And the failure it
/// must not bring back: the one `20270136` was written for, where an order sat
/// `pending` with no request and was invisible to every captain.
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

  test('the trigger fires on the move into preparing, not on insert', () {
    expect(sql, contains('after update of status'));
    expect(sql, contains('when (new.status = \'preparing\' and new.request_id is null)'));
    // The negative that matters: the insert-time dispatch is gone.
    final String trigger = sql.substring(sql.indexOf('drop trigger if exists trg_kitchen_order_dispatch'));
    expect(trigger, isNot(contains('after insert')));
  });

  test('it covers every route to "ready", not only her button', () {
    // A trigger on the transition fires whoever moves the row — an admin, a
    // future screen, a migration — which is what stops the original bug coming
    // back through a path that forgets to call dispatch.
    expect(sql, contains('for each row'));
    expect(sql, contains('execute function public.trg_kitchen_order_dispatch();'));
    // And the function refuses anything that is not that transition.
    expect(sql, contains("if new.status <> 'preparing' or new.request_id is not null then"));
  });

  test('the original failure is still covered: no order sits invisible', () {
    // 20270136 exists because two orders had no request and nobody was told. The
    // replacement does not silently drop the case: an order nobody accepts is
    // reported to the operator instead.
    expect(old, contains('sat pending with request_id null'));
    expect(sql, contains('notify_kitchen_orders_awaiting_acceptance'));
    expect(sql, contains("where o.status in ('pending', 'accepted')"));
    expect(sql, contains('o.request_id is null'));
  });

  test('the safety net tells a person, and tells them once', () {
    expect(sql, contains("from public.users where role = 'admin'"));
    // One notification per order: the payload names it and the insert is skipped
    // when it already exists.
    expect(sql, contains("n.payload->>'kind' = 'kitchen_order_unaccepted'"));
    expect(sql, contains("'kitchen_order_unaccepted'"));
    // It never dispatches a captain: no call to the dispatch function here.
    final String notify = sql.substring(sql.indexOf('create or replace function public.notify_kitchen_orders_awaiting_acceptance'));
    expect(notify, isNot(contains('dispatch_kitchen_order_internal')));
  });

  test('a cancelled or unaccepted order cannot reach the trigger', () {
    // The state machine refuses the move into `preparing` from anything but
    // `accepted` (20270110), and the trigger only fires on that transition.
    expect(sql, contains("new.status = 'preparing'"));
    expect(sql, isNot(contains("when (new.status = 'cancelled'")));
  });

  test('both pins are written on the request at dispatch', () {
    expect(sql, contains('drop_lat, drop_lng, drop_address, notes'));
    expect(sql, contains("v_order.address->>'lat'"));
    expect(sql, contains("v_order.address->>'lng'"));
    // A hand-typed address must not raise.
    expect(sql, contains('exception when others then'));
  });

  test('the dispatch function keeps its guards', () {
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
}
