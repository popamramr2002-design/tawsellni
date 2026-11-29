import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// K2.1 — the SQL contract of the shipment auction (migration 0054).
///
/// There is no local Postgres in this repository, so the suite pins what the
/// migration must and must not contain. The behavioural cases live in
/// `supabase/verify_0054.sql` and have to be run on the project; this file keeps
/// a refactor from silently dropping the row lock, the COD branch or the
/// idempotency the owner asked for.
String sqlOf(String file) => File('supabase/migrations/$file')
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

void main() {
  final String sql = sqlOf('0054_shipment_auction.sql');
  final String raw = File('supabase/migrations/0054_shipment_auction.sql').readAsStringSync();
  final String verify = File('supabase/verify_0054.sql').readAsStringSync();

  test('the migration exists and is wired into APPLY_ALL', () {
    expect(File('supabase/migrations/0054_shipment_auction.sql').existsSync(), isTrue);
    expect(File('supabase/APPLY_ALL.sql').readAsStringSync(), contains('0054_shipment_auction'));
  });

  test('adds the seven settlement columns idempotently', () {
    for (final String column in <String>[
      'assigned_at',
      'payment_status',
      'payment_deadline',
      'payment_channel',
      'cod_amount',
      'platform_fee',
      'cod_collected_at',
    ]) {
      expect(sql, contains('add column if not exists $column'), reason: column);
    }
  });

  test('widens the status check to accept `assigned`', () {
    expect(sql, contains('drop constraint if exists shipments_status_check'));
    expect(sql, contains('add constraint shipments_status_check'));
    expect(sql, contains("'pending', 'assigned', 'picked_up'"));
  });

  test('constrains payment_status to the five settlement states', () {
    expect(sql, contains('shipments_payment_status_check'));
    for (final String state in <String>[
      'pending',
      'paid_to_platform',
      'cod_to_carrier',
      'cod_collected',
      'refunded',
    ]) {
      expect(sql, contains("'$state'"), reason: state);
    }
  });

  test('does not overload the existing payment_method column', () {
    // 0033 already owns `payment_method` (the rider's method code). The
    // settlement channel is a new column, so no row is rewritten.
    expect(sql, isNot(contains('add column if not exists payment_method')));
    expect(sql, contains('add column if not exists payment_channel'));
    expect(sql, contains("check (payment_channel is null or payment_channel in ('wallet', 'cod', 'prepaid'))"));
  });

  test('the auction index is partial on exactly the feed predicate', () {
    expect(sql, contains('create index if not exists idx_shipments_available'));
    expect(sql, contains('where carrier_id is null and status = \'pending\''));
  });

  test('seeds the three settings without overwriting admin values', () {
    for (final String key in <String>[
      'shipment_payment_grace_minutes',
      'shipment_auto_assign_deadline_minutes',
      'shipment_platform_fee_percent',
    ]) {
      expect(sql, contains(key), reason: key);
    }
    expect(sql, contains('on conflict (key) do nothing'));
  });

  test('one read policy covers rider, carrier, captain auction and admin', () {
    expect(sql, contains('create policy "shipments captain read"'));
    expect(sql, contains('rider_id = auth.uid()'));
    expect(sql, contains('carrier_id = auth.uid()'));
    expect(sql, contains("u.role = 'captain'"));
    expect(sql, contains('is_admin()'));
    // The old rider-only policy must not survive next to the new one.
    expect(sql, isNot(contains('create policy "shipments rider read"')));
  });

  test('accept locks the row so two captains cannot both win', () {
    expect(sql, contains('function public.captain_accept_shipment(p_shipment_id uuid)'));
    expect(sql, contains('security definer'));
    expect(sql, contains('for update skip locked'));
    expect(sql, contains("'shipment_not_available'"));
  });

  test('accept refuses a caller who is not a captain', () {
    expect(sql, contains("coalesce(u.role = 'captain', false)"));
    expect(sql, contains("'not_a_captain'"));
  });

  test('accept creates a wallet row when the captain has none', () {
    expect(sql, contains('insert into public.wallets (user_id, balance)'));
    expect(sql, contains('on conflict (user_id) do nothing'));
  });

  test('accept pays immediately when the balance covers the price', () {
    expect(sql, contains('if v_balance >= v_shipment.price then'));
    expect(sql, contains('payment_status = \'paid_to_platform\''));
    expect(sql, contains("'amount_due', 0"));
  });

  test('accept grants a deadline when the balance is short', () {
    expect(sql, contains('make_interval(mins => v_grace)'));
    expect(sql, contains('payment_deadline = v_deadline'));
    expect(sql, contains("'grace_until', v_deadline"));
    expect(sql, contains("'amount_due', v_shipment.price - v_balance"));
  });

  test('COD is settled without touching the wallet at acceptance', () {
    final int codBranch = sql.indexOf("if v_shipment.payment_status = 'cod_to_carrier'");
    final int walletBranch = sql.indexOf('if v_balance >= v_shipment.price');
    expect(codBranch, greaterThan(-1));
    expect(walletBranch, greaterThan(codBranch));
    expect(sql, contains("'cod_amount', v_cod"));
    expect(sql, contains('payment_deadline = null'));
  });

  test('money writes use the existing tx_type enum values', () {
    // `shipment_payment` is not a member of tx_type; the draft's value would
    // have failed at runtime.
    expect(sql, isNot(contains("'shipment_payment'")));
    expect(sql, contains("'adjustment'"));
    expect(sql, contains("'commission'"));
    expect(sql, contains('insert into public.transactions (user_id, type, amount, status, ref, note)'));
    expect(sql, contains("'completed'"));
  });

  test('late payment re-checks the balance and reports it', () {
    expect(sql, contains('function public.captain_pay_shipment(p_shipment_id uuid)'));
    expect(sql, contains("'insufficient_balance'"));
    expect(sql, contains("'balance', v_balance"));
    expect(sql, contains("'required', v_shipment.price"));
  });

  test('COD collection records the delivery and the platform fee', () {
    expect(sql, contains('function public.captain_collect_cod(p_shipment_id uuid)'));
    expect(sql, contains("status = 'delivered'"));
    expect(sql, contains("payment_status = 'cod_collected'"));
    expect(sql, contains('shipment_platform_fee_percent'));
    expect(sql, contains('insert into public.shipment_checkpoints'));
  });

  test('expired deadlines return the parcel to the auction and notify', () {
    expect(sql, contains('function public.check_shipment_payment_deadlines()'));
    expect(sql, contains('carrier_id = null'));
    expect(sql, contains("cancel_reason = 'payment_timeout'"));
    expect(sql, contains('insert into public.notifications (user_id, title, body, payload)'));
    expect(sql, contains("'shipment_payment_timeout'"));
  });

  test('the cron job is only scheduled when pg_cron exists', () {
    expect(sql, contains("if exists (select 1 from pg_extension where extname = 'pg_cron')"));
    expect(sql, contains("cron.schedule( 'check-shipment-deadlines', '*/2 * * * *'"));
  });

  test('the deadline sweep is service-role only', () {
    expect(sql, contains('revoke all on function public.check_shipment_payment_deadlines() from anon'));
    expect(
      sql,
      contains('revoke all on function public.check_shipment_payment_deadlines() from authenticated'),
    );
    expect(sql, contains('grant execute on function public.captain_accept_shipment(uuid) to authenticated'));
  });

  test('every statement can run twice', () {
    expect(RegExp(r'create table (?!if not exists)').hasMatch(sql), isFalse);
    expect(RegExp(r'add column (?!if not exists)').hasMatch(sql), isFalse);
    expect(RegExp(r'create index (?!if not exists)').hasMatch(sql), isFalse);
    expect(sql, contains('create or replace function'));
    expect(raw, contains('re-running the file'));
  });

  test('the verification script covers columns, constraints, RPCs and cron', () {
    expect(verify, contains("'columns'"));
    expect(verify, contains('shipments_status_check'));
    expect(verify, contains('captain_accept_shipment'));
    expect(verify, contains('captain_collect_cod'));
    expect(verify, contains('cron.job'));
    expect(verify, contains('no_assigned_without_state'));
  });
}
