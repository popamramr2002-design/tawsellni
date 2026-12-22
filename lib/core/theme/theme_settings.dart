import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'app_colors.dart';
import 'theme_tokens.dart';

/// Reads the admin-managed theme row (`app_settings` where key = 'theme').
///
/// The table is readable by everyone and writable only by admins (see
/// `supabase/migrations/0012_app_settings.sql`), so the app can apply the brand
/// before sign-in. Any failure keeps the built-in defaults.
///
/// The row now carries `theme_id` — one of [ThemeRegistry.all] — instead of the
/// eight loose colours it used to hold. A row written before the theme system
/// has no `theme_id`, so it resolves to [ThemeRegistry.defaultId] and the app
/// keeps working; the old eight-colour editor is superseded by the picker.
/// What the last read of the published theme actually did.
///
/// The read used to fail quietly and leave the default in place, which is
/// indistinguishable from "the admin never published a theme" — that is how a
/// saved theme went missing for a day. Every outcome is recorded here so the
/// settings screen can say so out loud.
enum ThemeReadOutcome {
  /// No Supabase project configured (demo mode).
  unconfigured,

  /// The read worked and a known theme was selected.
  applied,

  /// No `theme` row at all.
  noRow,

  /// The row exists but carries no usable `theme_id`.
  noValue,

  /// `theme_id` names a theme this build does not have.
  unknownId,

  /// The request threw (network, RLS, timeout).
  error,
}

class ThemeSettings {
  const ThemeSettings._();

  /// Result of the last [applyRemote], for the screen that reports it.
  static ThemeReadOutcome lastOutcome = ThemeReadOutcome.unconfigured;
  static String? lastError;

  static const String rowKey = 'theme';

  /// Bounds for `app_settings.font_scale` (ThemeController clamps to these).
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.35;

  /// The theme id the admin published, or `null` when the row predates themes.
  static String? themeId;

  /// Typography read from the same `theme` row (columns added in migration 0023).
  /// `null` keeps the bundled defaults.
  static String? fontFamily;
  static double? fontScale;

  /// Reads `theme_id` from the row's jsonb value and selects it in the registry.
  /// Returns whether a known theme was published.
  static Future<bool> applyRemote() async {
    lastError = null;
    if (!AppConfig.hasSupabase) {
      lastOutcome = ThemeReadOutcome.unconfigured;
      return false;
    }
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) {
        lastOutcome = ThemeReadOutcome.noRow;
        return false;
      }
      final Object? value = row['value'];
      if (value is! Map) {
        lastOutcome = ThemeReadOutcome.noValue;
        return false;
      }
      final Object? stored = value['theme_id'];
      if (stored is! String || stored.trim().isEmpty) {
        lastOutcome = ThemeReadOutcome.noValue;
        return false;
      }
      themeId = stored.trim();
      final bool known = ThemeRegistry.select(themeId);
      lastOutcome = known ? ThemeReadOutcome.applied : ThemeReadOutcome.unknownId;
      return known;
    } catch (error) {
      // A missing table or an offline device must never block startup, but the
      // reason is kept so the settings screen can show it instead of pretending
      // the admin never chose a theme.
      lastOutcome = ThemeReadOutcome.error;
      lastError = '$error';
      return false;
    }
  }

  /// Writes `theme_id` into the same row the admin panel writes, keeping the
  /// keys already there (the panel's value object is shared).
  ///
  /// Returns whether the row was saved. A false here is not "nothing happened":
  /// the caller has already applied the theme locally and must say that the
  /// account was not updated.
  static Future<bool> publish(String id) async {
    if (!ThemeRegistry.all.any((ThemeSpec spec) => spec.id == id)) return false;
    if (!AppConfig.hasSupabase) return false;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      final Object? value = row?['value'];
      final Map<String, dynamic> merged = <String, dynamic>{
        if (value is Map) ...Map<String, dynamic>.from(value),
        'theme_id': id,
      };
      await client.from('app_settings').upsert(<String, dynamic>{
        'key': rowKey,
        'value': merged,
        'updated_at': DateTime.now().toIso8601String(),
      });
      themeId = id;
      lastOutcome = ThemeReadOutcome.applied;
      return true;
    } catch (error) {
      lastError = '$error';
      return false;
    }
  }

  /// Reads `font_family` / `font_scale` from the admin-managed theme row.
  /// Applied whenever Supabase is configured so the dashboard's font choice
  /// («إعدادات متقدمة») takes effect without a separate feature flag.
  static Future<void> applyRemoteFonts() async {
    if (!AppConfig.hasSupabase) return;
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

  /// The eight-key view of the active palette, kept for the screens that still
  /// ask for an [AppPalette].
  static AppPalette get palette => AppColors.palette;
}
