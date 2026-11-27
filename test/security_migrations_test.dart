import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Contract tests for 0047 (admin 2FA enforced) and 0048 (GDPR deletion).
///
/// They do not run SQL — `supabase/verify_0047.sql` and `verify_0048.sql` are the
/// measured checks. These keep the properties that are easy to lose in a later
/// edit: idempotent DDL, no client access to the secret/TOTP helpers, a delete
/// RPC that takes no user id, and the two rules that make 2FA and deletion real
/// (the 12-hour `is_admin()` window and the auth-session kill).
String sqlOf(String file) => File(file)
    .readAsStringSync()
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('--'))
    .join('\n')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

void main() {
  group('0047 — admin 2FA', () {
    final String sql = sqlOf('supabase/migrations/0047_admin_2fa_enforce.sql');

    test('exists and is idempotent', () {
      expect(File('supabase/migrations/0047_admin_2fa_enforce.sql').existsSync(), isTrue);
      expect(sql, contains('add column if not exists failed_attempts'));
      expect(sql, contains('add column if not exists locked_until'));
      expect(sql, contains('add column if not exists last_step'));
    });

    test('is_admin() requires a factor verified in the last 12 hours', () {
      expect(sql, contains('create or replace function public.is_admin()'));
      expect(sql, contains("interval '12 hours'"));
      expect(sql, contains('user_two_factor'));
    });

    test('the role-only helper exists for recovery', () {
      expect(sql, contains('create or replace function public.is_admin_role()'));
    });

    test('TOTP and secret helpers are not executable by clients', () {
      expect(sql, contains('revoke all on function public._totp_at(bytea, bigint) from public, anon, authenticated'));
      expect(sql, contains('revoke all on function public._base32_decode(text) from public, anon, authenticated'));
      expect(sql, contains('revoke all on function public._admin_2fa_check(uuid, text) from public, anon, authenticated'));
      // The table revoke lives in 0046; 0047 must not re-grant it.
      expect(
        sqlOf('supabase/migrations/0046_2fa_columns.sql'),
        contains('revoke all on public.user_two_factor from anon, authenticated'),
      );
    });

    test('enrolment, verification and disabling are exposed as RPCs', () {
      for (final String name in <String>[
        'admin_2fa_begin',
        'admin_2fa_confirm',
        'admin_2fa_verify',
        'admin_2fa_disable',
      ]) {
        expect(sql, contains('function public.$name('), reason: name);
      }
    });

    test('lockout, replay protection and hashed recovery codes are present', () {
      expect(sql, contains('interval \'15 minutes\''));
      expect(sql, contains('v_step <= coalesce(v_row.last_step, 0)'));
      expect(sql, contains('digest(upper(replace'));
      expect(sql, contains('array_remove(recovery_codes, v_hash)'));
    });
  });

  group('0048 — GDPR deletion', () {
    final String sql = sqlOf('supabase/migrations/0048_account_deletion.sql');

    test('adds the deletion columns idempotently', () {
      expect(sql, contains('add column if not exists deleted_at timestamptz'));
      expect(sql, contains('add column if not exists deletion_reason text'));
    });

    test('delete_my_account takes no user id', () {
      expect(
        sql,
        contains('create or replace function public.delete_my_account(p_reason text default null)'),
      );
      expect(sql, isNot(contains('p_user_id text default null')));
    });

    test('deletion ends sessions and bans the auth user', () {
      expect(sql, contains('delete from auth.sessions where user_id = v_user'));
      expect(sql, contains("update auth.users set banned_until = 'infinity'"));
    });

    test('a captain row pinned by trips is anonymised instead of dropped', () {
      expect(sql, contains('exception when foreign_key_violation'));
      expect(sql, contains("deletion_reason = 'purged_tombstone'"));
    });

    test('admin-only paths are not grantable to anon or authenticated', () {
      expect(sql, contains('revoke all on function public.purge_deleted_accounts(int) from public, anon, authenticated'));
      expect(sql, contains('revoke all on function public.delete_my_account(text) from public, anon'));
      expect(sql, contains('grant execute on function public.delete_my_account(text) to authenticated'));
    });
  });

  group('verification scripts', () {
    test('0047 includes the published RFC 6238 vectors', () {
      final String verify = File('supabase/verify_0047.sql').readAsStringSync();
      expect(verify, contains("'287082'"));
      expect(verify, contains("'081804'"));
    });

    test('0048 checks that the purge cannot be called by clients', () {
      final String verify = File('supabase/verify_0048.sql').readAsStringSync();
      expect(verify, contains("'authenticated may not purge'"));
      expect(verify, contains("'anon may not purge'"));
    });
  });
}
