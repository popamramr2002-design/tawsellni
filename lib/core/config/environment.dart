import 'app_config.dart';

/// Which backend the app talks to.
///
/// `demo` is the shipped default: in-memory repositories, no network, no
/// credentials. `staging` and `production` both mean "real Supabase project" and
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

  /// Supabase is wanted when the build says staging/production, **or** when a
  /// project was linked from the in-app `/connect` screen (the documented
  /// runtime path, which has no `--dart-define=ENV`). Demo stays the default.
  static bool get useBackend => useSupabase || AppConfig.usesRuntimeConfig;
}
