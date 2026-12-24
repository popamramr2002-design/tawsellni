import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Her own figures, asserted on the SQL itself.
///
/// Three numbers, and each one is wrong in a way a cook would notice: a count
/// that includes the orders she refused, a "pending" that includes orders already
/// paid, or a pending amount that carries the delivery fee she is not paid.
void main() {
  final String sql = File(
    'supabase/migrations/20270168_kitchen_order_count.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  test('the file is named where the replay reads', () {
    expect(replay, contains('20270168_kitchen_order_count.sql'));
  });

  test('it is scoped to her own kitchens, through the membership table', () {
    expect(sql, contains('from public.kitchen_members where user_id = auth.uid()'));
    expect(sql, contains('join mine m on m.kitchen_id = o.kitchen_id'));
  });

  test('the month is the Cairo month, not UTC', () {
    // A kitchen cooking until two in the morning must not have its late orders
    // counted into the wrong month.
    expect(sql, contains("date_trunc('month', (now() at time zone 'Africa/Cairo'))"));
    expect(sql, contains("(t.month_start_local at time zone 'Africa/Cairo')"));
  });

  test('a refused or cancelled order is not work she did', () {
    expect(sql, contains("o.status not in ('rejected', 'cancelled')"));
  });

  test('pending is exactly the states whose money has not reached her', () {
    // 20270167 pays at `on_the_way`, so `on_the_way` and everything after it are
    // paid and must not be counted as pending.
    expect(
      sql,
      contains("o.status in ('pending', 'accepted', 'preparing', 'dispatching', 'dispatch_stalled')"),
    );
    expect(sql, isNot(contains("'on_the_way', 'delivered'")));
  });

  test('the pending amount is the food, never the order total', () {
    expect(sql, contains('coalesce(sum(o.subtotal), 0)'));
    expect(sql, isNot(contains('sum(o.total)')));
    expect(sql, isNot(contains('o.delivery_fee')));
  });

  test('it is definer, pinned, and not callable anonymously', () {
    expect(sql, contains('security definer'));
    expect(sql, contains('set search_path = public, pg_temp'));
    expect(sql, contains('revoke all on function public.my_kitchen_figures() from public, anon;'));
    expect(sql, contains('grant execute on function public.my_kitchen_figures() to authenticated;'));
  });
}
