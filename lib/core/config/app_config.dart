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
  /// The currency mark, in the two forms the app can print. One entry, two
  /// representations: the Arabic UI shows [currencySymbolAr], the English UI
  /// shows [currencySymbolEn], and nothing else decides. [currencySymbol] stays
  /// as the Arabic form so existing call sites keep their meaning.
  static const String currencySymbolAr = 'ج.م';
  static const String currencySymbolEn = 'EGP';
  static const String currencySymbol = currencySymbolAr;

  /// The mark for a UI language.
  static String currencySymbolFor({required bool isArabic}) =>
      isArabic ? currencySymbolAr : currencySymbolEn;
  static const String countryDialCode = '+20';
  static const int phoneDigits = 11;

  /// The code's length. Six digits, and it is not the password's length: the code
  /// is read off a WhatsApp message and typed quickly, the password is chosen and
  /// remembered. The owner asked for the two to be different on purpose, so they
  /// are two constants, not one used twice.
  static const int otpLength = 6;

  /// The password's length: eight digits, typed on the numeric keypad.
  ///
  /// It must match `PASSWORD_LENGTH` in `supabase/functions/_shared/phone.ts`,
  /// which is where the server checks it. `test/login_rules_test.dart` pins the
  /// number on this side.
  static const int passwordLength = 8;

  /// How many wrong codes one issued code survives before it is spent.
  static const int codeAttempts = 3;

  /// How long a login code stays valid, said out loud on the login screen.
  static const int codeValidityMinutes = 5;
  static const int otpResendSeconds = 45;
  static const Duration captainLocationInterval = Duration(seconds: 7);

  /// Fallback only. The company commission is owned by the admin panel: the
  /// `app_settings` row `commission_rides`, which `company_commission_rate()`
  /// reads in the database and which the captain screens read through
  /// [AppSettings.commissionRides]. This constant applies only when that row has
  /// never been saved, and it mirrors the value migration 20270103 seeds.
  static const double fallbackCommissionRate = 10;

  /// Fallback only. طازة charges the delivery fee and the minimum basket the
  /// admin sets per region in `app_settings.market_zones` (`MarketZone`); these
  /// apply when no region covers the address.
  static const double marketDeliveryFee = 15;
  static const double marketMinOrder = 50;

  static const Duration requestSearchWindow = Duration(minutes: 15);

  static bool get hasSupabase => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  static bool get demoMode => !hasSupabase || (demoModeFlag && !usesRuntimeConfig);
}
