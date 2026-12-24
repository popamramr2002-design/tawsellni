import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The two operator notifications, asserted on the SQL itself.
///
/// The failure modes here are the ones that make an operator mute his phone: a
/// sweep that notifies every minute, two notifications about two different
/// problems for one order, or an alert with nothing to press.
void main() {
  final String sql = File(
    'supabase/migrations/20270170_kitchen_operator_notifications.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  final String stage1 = sql.substring(
    sql.indexOf('create or replace function public.notify_operator_order_accepted'),
    sql.indexOf('-- ── Stage 2'),
  );
  final String stage2 = sql.substring(
    sql.indexOf('create or replace function public.notify_kitchen_orders_without_captain'),
    sql.indexOf('-- ── The two must not both fire'),
  );

  test('the file is named where the replay reads', () {
    expect(replay, contains('20270170_kitchen_operator_notifications.sql'));
  });

  test('stage 1 fires on her accept, and only on her accept', () {
    expect(sql, contains('when (new.status = \'accepted\')'));
    expect(stage1, contains("if new.status <> 'accepted' then"));
    expect(stage1, isNot(contains("'pending'")));
  });

  test('stage 1 carries the kitchen, the dishes, the amount and the deadline', () {
    expect(stage1, contains("v_kitchen.name"));
    expect(stage1, contains('jsonb_array_length(new.items)'));
    expect(stage1, contains('new.subtotal'));
    expect(stage1, contains('make_interval(mins => v_prep)'));
    expect(stage1, contains("'leaves_by', v_leaves"));
  });

  test('stage 2 offers the three moves, in the payload as well as the words', () {
    expect(stage2, contains("'call_captain'"));
    expect(stage2, contains("'raise_delivery_fee'"));
    expect(stage2, contains("'cancel_and_refund'"));
  });

  test('both stages notify once per order, not once per sweep', () {
    expect(stage1, contains("n.payload->>'kind' = 'kitchen_order_accepted'"));
    expect(stage2, contains("n.payload->>'kind' = 'kitchen_order_no_captain'"));
    // The sweep is the one that would buzz every minute, so its guard is the one
    // that matters most.
    expect(stage2, contains('and not exists ('));
  });

  test('she hears it too, once, and quietly', () {
    expect(stage2, contains('from public.kitchen_members where kitchen_id'));
    expect(stage2, contains("'kitchen_order_no_captain_cook'"));
    // A separate kind per audience: her line and his line are different events.
    expect(stage2, contains("n.user_id = v_cook.user_id"));
  });

  test('no customer number reaches the operator', () {
    expect(sql, isNot(contains('customer_phone')));
    expect(sql, isNot(contains("address->>'phone'")));
  });

  test('the awaiting-acceptance sweep is narrowed to pending, so the two cannot collide', () {
    final String narrowed = sql.substring(sql.indexOf('create or replace function public.notify_kitchen_orders_awaiting_acceptance'));
    expect(narrowed, contains("where o.status = 'pending'"));
    expect(narrowed, isNot(contains("in ('pending', 'accepted')")));
  });

  test('the deadline is the admin-editable setting, not a constant', () {
    // Read through the helper 20270108 ships: the row is `{"minutes": 5}`, and a
    // bare jsonb-to-integer cast raises on an object every time the sweep runs.
    expect(stage2, contains('public.kitchen_dispatch_timeout_minutes()'));
    // Only the comment explains the cast; no cast survives in code.
    final int mentions = RegExp('value::integer').allMatches(stage2).length;
    final int comments = RegExp('--.*value::integer').allMatches(stage2).length;
    expect(mentions, comments, reason: 'a bare cast in code raises every minute');
    expect(stage2, contains('make_interval(mins => v_minutes)'));
  });
}
