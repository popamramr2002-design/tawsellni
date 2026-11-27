import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/setup/domain/project_credentials.dart';

String _jwt(Map<String, Object?> payload) {
  String segment(Map<String, Object?> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${segment(<String, Object?>{'alg': 'HS256', 'typ': 'JWT'})}'
      '.${segment(payload)}'
      '.signature';
}

void main() {
  group('validateUrl', () {
    test('accepts a standard project URL', () {
      expect(ProjectCredentials.validateUrl('https://abcdefghijklmnopqrst.supabase.co'), isNull);
    });

    test('accepts a custom https domain', () {
      expect(ProjectCredentials.validateUrl('https://api.tawsellni.com'), isNull);
    });

    test('normalises a trailing slash and /rest/v1', () {
      expect(
        ProjectCredentials.normalizeUrl(' https://abcdefghij.supabase.co/rest/v1/ '),
        'https://abcdefghij.supabase.co',
      );
    });

    test('rejects the dashboard URL with a useful message', () {
      final String? error =
          ProjectCredentials.validateUrl('https://supabase.com/dashboard/project/abcdefghij');
      expect(error, contains('رابط اللوحة'));
    });

    test('rejects plain http for a remote host', () {
      expect(
        ProjectCredentials.validateUrl('http://abcdefghij.supabase.co'),
        contains('https'),
      );
    });

    test('allows http on loopback for local development', () {
      expect(ProjectCredentials.validateUrl('http://localhost:54321'), isNull);
      expect(ProjectCredentials.validateUrl('http://127.0.0.1:54321'), isNull);
    });

    test('rejects a path, empty value and spaces', () {
      expect(ProjectCredentials.validateUrl('https://abcdefghij.supabase.co/auth/v1'), isNotNull);
      expect(ProjectCredentials.validateUrl(''), isNotNull);
      expect(ProjectCredentials.validateUrl('https://ab cd.supabase.co'), isNotNull);
    });
  });

  group('validateAnonKey', () {
    test('accepts an anon JWT', () {
      final String key = _jwt(<String, Object?>{'role': 'anon', 'iss': 'supabase'});
      expect(ProjectCredentials.validateAnonKey(key), isNull);
    });

    test('accepts a publishable key', () {
      expect(
        ProjectCredentials.validateAnonKey('sb_publishable_abcdefghijklmnopqrst'),
        isNull,
      );
    });

    test('rejects a secret key outright', () {
      expect(
        ProjectCredentials.validateAnonKey('sb_secret_abcdefghijklmnopqrst'),
        contains('مفتاح سري'),
      );
    });

    test('rejects a service_role JWT — the whole point of this guard', () {
      final String key = _jwt(<String, Object?>{'role': 'service_role'});
      expect(ProjectCredentials.validateAnonKey(key), contains('service_role'));
    });

    test('rejects short values, spaces and empty input', () {
      expect(ProjectCredentials.validateAnonKey('short'), isNotNull);
      expect(ProjectCredentials.validateAnonKey('abc def ghijklmnopqrst'), isNotNull);
      expect(ProjectCredentials.validateAnonKey(''), isNotNull);
    });
  });

  group('project identifiers', () {
    test('decodeJwtPayload returns the payload, or null for non-JWTs', () {
      final String key = _jwt(<String, Object?>{'role': 'anon'});
      expect(ProjectCredentials.decodeJwtPayload(key)?['role'], 'anon');
      expect(ProjectCredentials.decodeJwtPayload('sb_publishable_x'), isNull);
      expect(ProjectCredentials.decodeJwtPayload('a.b.c'), isNull);
    });

    test('host and projectRef come from the URL', () {
      const ProjectCredentials credentials = ProjectCredentials(
        url: 'https://abcdefghijklmnopqrst.supabase.co',
        anonKey: 'sb_publishable_abcdefghijklmnopqrst',
      );
      expect(credentials.host, 'abcdefghijklmnopqrst.supabase.co');
      expect(credentials.projectRef, 'abcdefghijklmnopqrst');
      expect(credentials.isValid, isTrue);
    });
  });
}
