import 'dart:io' show Platform;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/config/environment.dart';

/// Shared plumbing for the three integration suites (D5).
///
/// Nothing here runs unless the build is told it is staging/production *and*
/// Supabase credentials are present: every suite passes [liveSkip] to `skip`
/// when [liveEnabled] is false, so `flutter test` stays offline by default.
// The live test accounts' password used to be a literal on the next line. The
// repository is public, so that string was the way in to real accounts on the
// live backend, and deleting the line would not have fixed it: the history keeps
// it. It now comes from `--dart-define=LIVE_TEST_PASSWORD=...` or from the
// `LIVE_TEST_PASSWORD` environment variable. With neither set the live suites
// skip and say why; they do not fail, because a suite that cannot sign in must
// not turn a build red.

/// The live test accounts' password, or '' when it was not supplied.
const String _definedTestPassword = String.fromEnvironment('LIVE_TEST_PASSWORD');

final String testPassword = _definedTestPassword.isNotEmpty
    ? _definedTestPassword
    : (Platform.environment['LIVE_TEST_PASSWORD'] ?? '');
const String riderEmail = 'rider-test@tawsila.local';
const String captainEmail = 'captain-test@tawsila.local';
const String parentEmail = 'parent-test@tawsila.local';
const String adminEmail = 'admin-test@tawsila.local';

/// The rider-test account's deterministic id (`md5(email)::uuid`, see
/// `supabase/SEED_TEST_USERS.sql`).
const String riderTestId = '95f920d7-e480-0873-46c5-64920fe5a4cb';

/// Why a live suite is skipping, in the words the runner prints.
String get liveSkip => testPassword.isEmpty
    ? 'Skipped: no live credentials. Set LIVE_TEST_PASSWORD (and ENV, SUPABASE_URL, '
        'SUPABASE_ANON_KEY) to run this suite against the live backend.'
    : 'Needs --dart-define=ENV=staging + SUPABASE_URL/SUPABASE_ANON_KEY and the seeded test users';

bool _initialized = false;

bool get liveEnabled {
  EnvironmentConfig.initialize();
  return EnvironmentConfig.useSupabase &&
      AppConfig.hasSupabase &&
      testPassword.isNotEmpty;
}

Future<void> ensureSupabase() async {
  if (_initialized) return;
  // The Supabase client persists sessions through shared_preferences, which has
  // no platform channel in the pure Dart VM used by `flutter test`. Seed an
  // in-memory store so Supabase.initialize() succeeds; persistence is not
  // under test here.
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
  );
  _initialized = true;
}

/// Signs in a seeded test account and returns its auth user.
Future<User> signInTestUser(String email) async {
  if (testPassword.isEmpty) {
    throw StateError(
      'No LIVE_TEST_PASSWORD: the live suites must skip, not sign in.',
    );
  }
  await ensureSupabase();
  final AuthResponse response = await Supabase.instance.client.auth.signInWithPassword(
    email: email,
    password: testPassword,
  );
  final User? user = response.user;
  if (user == null) {
    throw StateError('signInWithPassword returned no user for $email');
  }
  return user;
}

Future<void> signOutTestUser() async {
  if (!_initialized) return;
  await Supabase.instance.client.auth.signOut();
}
