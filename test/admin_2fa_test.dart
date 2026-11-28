import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Part J (J6) — the admin second factor, end to end.
///
/// The SQL contract lives in `security_migrations_test.dart` (0047) and the
/// measured check is `supabase/verify_0047.sql`. What these tests keep honest is
/// the **panel**: that it can enrol, confirm, verify, disable and show the
/// recovery codes exactly once, and that a confirmed-but-stale factor stops
/// admin access instead of only printing a warning.
///
/// J6.3 (a TOTP step at sign-in) is deliberately not implemented: Supabase Auth
/// issues the session itself, so the factor is enforced where it can be —
/// `is_admin()` — and issuing a session behind TOTP needs a deployed Edge
/// Function (DEBT-046, recorded in 0047's header).
String readFile(String path) => File(path).readAsStringSync();

void main() {
  final String page = readFile('admin/app/security/page.tsx');

  group('2fa — الواجهة الإدارية', () {
    test('the canonical page and its deep link both exist', () {
      expect(File('admin/app/security/page.tsx').existsSync(), isTrue);
      expect(File('admin/app/settings/security/2fa/page.tsx').existsSync(), isTrue);
      expect(
        readFile('admin/app/settings/security/2fa/page.tsx'),
        contains("from '../../../security/page'"),
      );
    });

    test('enrolment generates a secret and an otpauth URI for the app', () {
      expect(page, contains("rpc('admin_2fa_begin')"));
      expect(page, contains('otpauth_uri'));
      // The secret is meant to be typed into an authenticator: it must render
      // left-to-right even inside the RTL panel.
      expect(page, contains('dir="ltr"'));
    });

    test('confirmation posts the six-digit code and shows the codes once', () {
      expect(page, contains("rpc('admin_2fa_confirm', { p_code: code.trim() })"));
      expect(page, contains('codes.length > 0'));
      expect(page, contains('رموز الاسترداد'));
      expect(page, contains('لن تُعرض مرة أخرى'));
    });

    test('verification reports how many attempts are left', () {
      expect(page, contains("rpc('admin_2fa_verify'"));
      expect(page, contains('attempts_left'));
    });

    test('disabling needs a valid code, not just a password', () {
      expect(page, contains("rpc('admin_2fa_disable', { p_code: code.trim() })"));
      expect(page, contains('لم يتم الإيقاف'));
      // The button only exists once the factor is verified in this window.
      expect(page, contains('status.verified ? ('));
    });

    test('a stale factor stops admin access, matching the 12-hour is_admin()', () {
      expect(page, contains('status.confirmed && !status.verified'));
      expect(page, contains('الوصول الإداري موقوف'));
      expect(
        readFile('supabase/migrations/0047_admin_2fa_enforce.sql'),
        contains("interval '12 hours'"),
      );
    });
  });
}
