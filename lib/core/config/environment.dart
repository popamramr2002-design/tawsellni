import 'app_config.dart';

/// Which backend the app talks to.
///
/// `demo` is the default for a build with no credentials: in-memory
/// repositories, no network. A build that carries `SUPABASE_URL` and
/// `SUPABASE_ANON_KEY` is a backend build even without `ENV`. `staging` and `production` both mean "real Supabase project" and
/// differ only in the guardrails that read [EnvironmentConfig.isProduction].
///
/// The value comes from `--dart-define=ENV=staging|production`; anything else
/// (including a typo) falls back to [Environment.demo] so a build can never
/// silently point at a real project by accident.
enum Environment { demo, staging, production }

class EnvironmentConfig {
  static Environment current = Environment.demo;

  static void initialize({String? fromDartDefine}) {
    final env = fromDartDefine
        ?? const String.fromEnvironment('ENV', defaultValue: 'demo');
    current = switch (env) {
      'staging' => Environment.staging,
      'production' => Environment.production,
      _ => Environment.demo,
    };
  }

  static bool get useSupabase => current != Environment.demo;
  static bool get isProduction => current == Environment.production;

  /// Supabase is wanted when the build says staging/production, when a project
  /// was linked from the in-app `/connect` screen (the documented runtime path,
  /// which has no `--dart-define=ENV`), **or** when the build was given
  /// credentials at all.
  ///
  /// The last clause is what closes the Part K hole: the release workflow used
  /// to pass `SUPABASE_URL`/`SUPABASE_ANON_KEY` without `ENV`, so `useSupabase`
  /// stayed false and every repository silently fell back to its demo twin even
  /// though a real project was configured. A build holding credentials must
  /// never present demo data as if it came from the database.
  static bool get useBackend =>
      useSupabase || AppConfig.usesRuntimeConfig || AppConfig.hasSupabase;
}
