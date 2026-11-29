import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/config/environment.dart';

/// K1 — a build must never present demo repositories as if they were the
/// database.
///
/// `useBackend` used to be `useSupabase || usesRuntimeConfig`; the release
/// workflow passed credentials but no `ENV`, so every provider fell back to its
/// demo twin. These cases pin the three ways a build can reach the real project.
void main() {
  tearDown(() {
    EnvironmentConfig.current = Environment.demo;
    AppConfig.clearRuntime();
  });

  test('a plain build with no credentials and no ENV stays on demo', () {
    EnvironmentConfig.current = Environment.demo;
    AppConfig.clearRuntime();

    expect(EnvironmentConfig.useSupabase, isFalse);
    expect(EnvironmentConfig.useBackend, isFalse);
  });

  test('--dart-define=ENV=production turns the backend on', () {
    EnvironmentConfig.initialize(fromDartDefine: 'production');

    expect(EnvironmentConfig.current, Environment.production);
    expect(EnvironmentConfig.isProduction, isTrue);
    expect(EnvironmentConfig.useBackend, isTrue);
  });

  test('a project linked from /connect counts as a backend build', () {
    EnvironmentConfig.current = Environment.demo;
    AppConfig.applyRuntime(url: 'https://example.supabase.co', anonKey: 'public-key');

    expect(AppConfig.usesRuntimeConfig, isTrue);
    expect(AppConfig.hasSupabase, isTrue);
    expect(EnvironmentConfig.useBackend, isTrue);
  });

  test('credentials alone are enough — the release APK case', () {
    // No ENV define (the workflow used to omit it), only the two --dart-define
    // values every release build carries.
    EnvironmentConfig.initialize(fromDartDefine: 'demo');
    EnvironmentConfig.current = Environment.demo;

    // `hasSupabase` reads compile-time defines, which are empty under `flutter
    // test`; the runtime path exercises the same clause without inventing a
    // build. The live APK check is reported separately.
    AppConfig.applyRuntime(url: 'https://example.supabase.co', anonKey: 'public-key');
    expect(EnvironmentConfig.useSupabase, isFalse);
    expect(EnvironmentConfig.useBackend, isTrue);
  });

  // Release-APK evidence. `flutter test` normally compiles with no defines, so
  // this case only runs when the same two values the workflow passes are given:
  //
  //   flutter test --dart-define=SUPABASE_URL=… \
  //     --dart-define=SUPABASE_ANON_KEY=… \
  //     --plain-name 'a build with credentials only'
  //
  // It asserts the exact hole Part K found: credentials without `ENV`.
  const String buildUrl = String.fromEnvironment('SUPABASE_URL');
  test(
    'a build with credentials only (the release APK case) uses the backend',
    () {
      EnvironmentConfig.initialize(fromDartDefine: 'demo');
      AppConfig.clearRuntime();

      expect(AppConfig.hasSupabase, isTrue);
      expect(EnvironmentConfig.useSupabase, isFalse);
      expect(EnvironmentConfig.useBackend, isTrue);
      expect(AppConfig.demoMode, isFalse);
    },
    skip: buildUrl.isEmpty
        ? 'compile with --dart-define=SUPABASE_URL/--dart-define=SUPABASE_ANON_KEY'
        : false,
  );

  test('an unknown ENV value falls back to demo', () {
    EnvironmentConfig.initialize(fromDartDefine: 'typo');
    AppConfig.clearRuntime();

    expect(EnvironmentConfig.current, Environment.demo);
    expect(EnvironmentConfig.useBackend, isFalse);
  });
}
