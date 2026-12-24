import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The settlement that pays the cook, asserted on the SQL itself.
///
/// There is no Postgres in this project's test environment, so the contract is
/// checked where it is written. Every assertion below is one that would either
/// cost the owner real money (a double credit) or leave a cook unpaid for food
/// she cooked and handed over.
void main() {
  final String sql = File(
    'supabase/migrations/20270167_kitchen_settlement.sql',
  ).readAsStringSync();
  final String replay = File('supabase/replay_order.txt').readAsStringSync();

  /// The body only, so an assertion about what the function does cannot match a
  /// line of the header comment explaining what it does.
  final String body = sql.substring(sql.indexOf(r'as $$'));

  test('the file is named where the replay reads', () {
    expect(replay, contains('20270167_kitchen_settlement.sql'));
  });

  test('she is paid on collection, not on delivery', () {
    // His words: «فلوسها بتدخل محفظتها أول ما المندوب يستلم الأكل من عندها، مش
    // بعد ما يوصل للعميل». `on_the_way` is that moment.
    expect(body, contains("if new.status <> 'on_the_way' then"));
    expect(body, contains('after update of status'));
    expect(body, contains('on public.kitchen_orders'));
    // The negative: delivery must not be the trigger.
    expect(body, isNot(contains("new.status = 'delivered'")));
  });

  test('the amount is the food, in full, and no commission is deducted', () {
    expect(body, contains('v_amount := coalesce(new.subtotal, 0);'));
    expect(body, contains('balance = balance + v_amount'));
    // Nothing reads the commission columns: the platform's revenue is the
    // service fee, and a settlement that deducted here would contradict the
    // model the owner confirmed.
    expect(body, isNot(contains('commission_pct')));
    expect(body, isNot(contains('commission_amount')));
    expect(body, isNot(contains('balance - ')));
  });

  test('a second credit for the same order is impossible', () {
    // The index is what makes it impossible rather than unlikely, and the wallet
    // is credited only when the guarded insert actually returned a row.
    expect(
      sql,
      contains('create unique index if not exists uniq_kitchen_settlement_ref'),
    );
    expect(sql, contains("where ref like 'kitchen_settlement:%'"));
    expect(body, contains('on conflict do nothing'));
    expect(body, contains('returning id into v_inserted'));
    expect(body, contains('if v_inserted is null then'));
  });

  test('money never leaves her wallet', () {
    // A failed delivery is the platform's loss, not hers. No clawback, no
    // reversal, no negative write anywhere in this file.
    expect(body, isNot(contains('balance -')));
    expect(body, isNot(contains("'withdraw'")));
    expect(body, isNot(contains('delete from')));
  });

  test('a kitchen with nobody linked is not an error and invents no payee', () {
    expect(body, contains('from public.kitchen_members'));
    expect(body, contains('if v_owner is null then'));
    // And it does not raise: a settlement that fails loudly would roll back the
    // status change that produced it.
    final Iterable<String> raises = body
        .split('\n')
        .where((String line) => line.trimLeft().startsWith('raise '));
    expect(raises, isEmpty, reason: raises.join('\n'));
  });

  test('her history line names the order in words she can read', () {
    expect(body, contains('مستحقات أكل بيتي — طلب #'));
    expect(body, contains("'kitchen_settlement:' || new.id::text"));
  });

  test('a wallet that does not exist yet is created, not skipped', () {
    expect(body, contains('insert into public.wallets (user_id) values (v_owner)'));
    expect(body, contains('on conflict (user_id) do nothing'));
  });

  test('it is definer, pinned, and not callable by a client', () {
    expect(sql, contains('security definer'));
    expect(sql, contains('set search_path = public, pg_temp'));
    expect(
      sql,
      contains(
        'revoke all on function public.kitchen_settle_on_collection() from public, anon, authenticated;',
      ),
    );
  });
}
