import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../config/feature_flags.dart';
import 'app_colors.dart';

/// Reads the admin-managed theme row (`app_settings` where key = 'theme').
///
/// The table is readable by everyone and writable only by admins (see
/// `supabase/migrations/0012_app_settings.sql`), so the app can apply the brand
/// colours before sign-in. Any failure keeps the built-in palette.
class ThemeSettings {
  const ThemeSettings._();

  static const String rowKey = 'theme';

  /// Bounds for `app_settings.font_scale` (ThemeController clamps to these).
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.35;

  /// Typography read from the same `theme` row (columns added in migration 0023).
  /// `null` keeps the bundled defaults.
  static String? fontFamily;
  static double? fontScale;

  static Future<AppPalette?> load() async {
    if (!AppConfig.hasSupabase) return null;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) return null;
      final Object? value = row['value'];
      if (value is! Map) return null;
      final Map<String, dynamic> stored = Map<String, dynamic>.from(value);
      // FALLBACK: a `theme` row saved before the navy redesign still holds the
      // retired cyan palette (#12A5DC) — or an explicit `font_family: Cairo`.
      // Such a row is not a real customisation (the dashboard simply never
      // wrote again), so the app must not restore the old look/font: it keeps
      // the built-in Navy/Orange defaults plus the bundled Tajawal family.
      if (AppPalette.looksLegacy(stored)) return null;
      return AppPalette.fromMap(stored);
    } catch (_) {
      // A missing table or offline device must never block startup.
      return null;
    }
  }

  /// Applies the remote palette (if any) and returns whether it was customised.
  static Future<bool> applyRemote() async {
    final AppPalette? palette = await load();
    if (palette == null) return false;
    AppColors.apply(palette);
    return true;
  }

  /// Reads `font_family` / `font_scale` — only when the remote switch is on, so
  /// a half-configured dashboard cannot change typography mid-release.
  static Future<void> applyRemoteFonts() async {
    if (!AppConfig.hasSupabase || !FeatureFlags.fontCustomizationEnabled) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('font_family, font_scale')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) return;
      final Object? family = row['font_family'];
      if (family is String && family.trim().isNotEmpty) fontFamily = family.trim();
      final Object? scale = row['font_scale'];
      if (scale is num) {
        fontScale = scale.toDouble().clamp(minFontScale, maxFontScale);
      }
    } catch (_) {
      // Offline or a database without 0023: keep the bundled typography.
    }
  }
}
