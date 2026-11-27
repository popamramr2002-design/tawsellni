/// Application configuration.
///
/// Nothing secret lives in this file or in the repository: the Supabase URL and
/// the **publishable** (anon) key are public by design and are protected by RLS.
/// The service-role key never reaches the app.
///
/// Two sources, in this order:
///  1. values saved from the in-app screen `/connect` (runtime, per device);
///  2. build-time values: `flutter run --dart-define=SUPABASE_URL=... \
///     --dart-define=SUPABASE_ANON_KEY=...`.
///
/// When neither is present the app runs in demo mode so the UI can be reviewed
/// end-to-end without a backend. `--dart-define=DEMO_MODE=true` forces demo mode
/// at build time, but an explicitly connected project always wins: otherwise the
/// connect screen would appear to do nothing.
class AppConfig {
  const AppConfig._();

  static const String _buildUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _buildAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static String? _runtimeUrl;
  static String? _runtimeKey;

  static const String googleMapsApiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static const bool demoModeFlag = bool.fromEnvironment('DEMO_MODE');

  static String get supabaseUrl => (_runtimeUrl ?? _buildUrl).trim();
  static String get supabaseAnonKey => (_runtimeKey ?? _buildAnonKey).trim();

  /// True when the current values came from the `/connect` screen (or storage),
  /// not from `--dart-define`.
  static bool get usesRuntimeConfig => (_runtimeUrl ?? '').isNotEmpty;

  /// Applies values entered in the app. Call before `Supabase.initialize`.
  static void applyRuntime({required String url, required String anonKey}) {
    _runtimeUrl = url.trim();
    _runtimeKey = anonKey.trim();
  }

  /// Drops the in-app values and falls back to the build-time ones.
  static void clearRuntime() {
    _runtimeUrl = null;
    _runtimeKey = null;
  }

  static const String currency = 'EGP';
  static const String currencySymbol = 'ج.م';
  static const String countryDialCode = '+20';
  static const int phoneDigits = 11;

  static const int otpLength = 4;
  static const int otpResendSeconds = 45;
  static const Duration captainLocationInterval = Duration(seconds: 7);

  /// Base company commission, in percent of the final trip price.
  static const double baseCommissionRate = 10;

  static const double marketDeliveryFee = 15;
  static const double marketMinOrder = 50;

  static const Duration requestSearchWindow = Duration(minutes: 15);

  static bool get hasSupabase => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  static bool get demoMode => !hasSupabase || (demoModeFlag && !usesRuntimeConfig);
}
