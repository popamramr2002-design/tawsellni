import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Her opening hours, asserted on the SQL itself.
///
/// There is no Postgres in this project's test environment, so the contract is
/// checked where it is written. Each assertion is one of the three rules the
/// owner set, or the arithmetic that is wrong in a way nobody notices until a
/// customer is told the wrong day.
void main() {
  final String sql = File(
    'supabase/migrations/20270166_kitchen_hours.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  final String openNow = sql.substring(
    sql.indexOf('create or replace function public.kitchen_open_now'),
    sql.indexOf('-- ── 4.'),
  );
  final String nextOpen = sql.substring(
    sql.indexOf('create or replace function public.kitchen_opens_next_at'),
    sql.indexOf('-- ── 5.'),
  );

  test('the file is named where the replay reads', () {
    expect(replay, contains('20270166_kitchen_hours.sql'));
  });

  test('rule 1: no schedule rows means the switch decides, never "closed"', () {
    // Every kitchen that exists tonight has no rows, so this line is the
    // migration path: nothing changes for them until she sets a week.
    expect(
      openNow,
      contains('when not exists (select 1 from public.kitchen_hours where kitchen_id = p_kitchen_id)'),
    );
    expect(openNow, contains('then true'));
  });

  test('rule 2: overnight windows are read from both sides of midnight', () {
    // Today's window that runs past midnight, after it opened…
    expect(openNow, contains('and h.closes_at <= h.opens_at'));
    expect(openNow, contains('and t.local_now::time >= h.opens_at'));
    // …and yesterday's, before it closed. Without this a 18:00–02:00 kitchen is
    // closed at 00:30, the busiest half hour of its night.
    expect(openNow, contains('(extract(dow from t.local_now)::smallint + 6) % 7'));
    expect(openNow, contains('and t.local_now::time < h.closes_at'));
  });

  test('rule 3: the toggle and the hours are an AND', () {
    // A kitchen whose switch is off is closed even inside her hours.
    expect(openNow, contains('where id = p_kitchen_id and is_open'));
    expect(openNow, contains('then false'));
  });

  test('the next opening is searched across the week, not just tomorrow', () {
    // A day with no row is not a candidate, so a kitchen that does not cook
    // tomorrow answers with the next day it does.
    expect(nextOpen, contains('generate_series(0, 7)'));
    expect(nextOpen, contains('kh.weekday = extract(dow from'));
    expect(nextOpen, contains('where (c.opens_local at time zone'));
    // Strictly after now: an opening that already happened is not "next".
    expect(nextOpen, contains('> t.ts'));
  });

  test('the storefront carries both answers and keeps a closed kitchen on the page',
      () {
    expect(sql, contains('public.kitchen_open_now(k.id) as is_open_now'));
    expect(sql, contains('public.kitchen_opens_next_at(k.id) as opens_next_at'));
    // The view's filter is still `status = 'active'` and nothing else: a clock
    // must never remove a kitchen.
    final String view = sql.substring(sql.indexOf('create view public.kitchen_cards'));
    // The filter is `status = 'active'` and nothing else — the clock is a column
    // on the card, not a condition on the row.
    expect(view, contains("where k.status = 'active';"));
    expect(view, isNot(contains('where k.status = \'active\' and')));
  });

  test('the order door refuses with the same function, and says when she opens', () {
    expect(sql, contains('if not public.kitchen_open_now(v_kitchen.id) then'));
    expect(sql, contains("'opens_next_at', public.kitchen_opens_next_at(v_kitchen.id)"));
    // The old boolean check must be gone from the restated function, or the two
    // could disagree.
    final String orderFn = sql.substring(
      sql.indexOf('CREATE OR REPLACE FUNCTION public.place_kitchen_order'),
    );
    expect(orderFn, isNot(contains('if not v_kitchen.is_open then')));
  });

  test('a half-applied week is impossible: validate everything, then replace', () {
    final String writer = sql.substring(
      sql.indexOf('create or replace function public.set_kitchen_hours'),
      sql.indexOf('-- ── 3.'),
    );
    final int validateAt = writer.indexOf('for v_day in select * from jsonb_array_elements(p_days) loop');
    final int deleteAt = writer.indexOf('delete from public.kitchen_hours');
    expect(validateAt, greaterThan(0));
    expect(deleteAt, greaterThan(validateAt));
  });

  test('a zero-length window is refused rather than stored', () {
    expect(sql, contains("return jsonb_build_object('error', 'empty_window'"));
  });

  test('her schedule is definer, pinned, and written only through the function', () {
    expect(sql, contains('security definer'));
    expect(sql, contains('set search_path = public, pg_temp'));
    expect(sql, contains('revoke all on function public.set_kitchen_hours(uuid, jsonb) from public, anon;'));
    // No write policy on the table: the function is the only writer.
    expect(sql, contains('create policy "a cook reads her hours" on public.kitchen_hours'));
    expect(sql, isNot(contains('for all using (is_kitchen_member(kitchen_id)')));
  });
}
