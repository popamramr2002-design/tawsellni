import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/config/environment.dart';

/// Shared plumbing for the three integration suites (D5).
///
/// Nothing here runs unless the build is told it is staging/production *and*
/// Supabase credentials are present: every suite passes [liveSkip] to `skip`
/// when [liveEnabled] is false, so `flutter test` stays offline by default.
const String testPassword = 'Test@123456';
const String riderEmail = 'rider-test@tawsila.local';
const String captainEmail = 'captain-test@tawsila.local';
const String parentEmail = 'parent-test@tawsila.local';
const String adminEmail = 'admin-test@tawsila.local';

/// The rider-test account's deterministic id (`md5(email)::uuid`, see
/// `supabase/SEED_TEST_USERS.sql`).
const String riderTestId = '95f920d7-e480-0873-46c5-64920fe5a4cb';

const String liveSkip =
    'Needs --dart-define=ENV=staging + SUPABASE_URL/SUPABASE_ANON_KEY and the seeded test users';

bool _initialized = false;

bool get liveEnabled {
  EnvironmentConfig.initialize();
  return EnvironmentConfig.useSupabase && AppConfig.hasSupabase;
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
