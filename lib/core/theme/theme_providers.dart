import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_colors.dart';
import 'theme_settings.dart';
import 'theme_tokens.dart';

/// Device-local appearance: which theme, and light / dark / system.
///
/// It lives next to the language preference (device, not account): a rider who
/// likes موكا on their own phone must not repaint the account's app on everyone
/// else's. The choice used to live only in a `StateProvider`, so it was lost on
/// every restart — which is why the dark switch looked like it "did nothing".
///
/// Two keys, deliberately separate: [themeId] says *which* palette, [mode] says
/// *how* to render it. Changing one never rewrites the other.
class AppearancePreference {
  AppearancePreference._();

  static const String _modeKey = 'app_theme_mode';
  static const String _themeIdKey = 'app_theme_id';
  static const String _localOnlyKey = 'app_theme_local_only';

  /// `system` is the default: a phone in dark mode gets the dark palette without
  /// anyone touching a setting, and the manual control is there for the people
  /// who want to override it.
  static ThemeMode _mode = ThemeMode.system;
  static String _themeId = ThemeRegistry.defaultId;

  /// True when this device chose a theme that could not be published (offline,
  /// or an account without write access). The published theme then stops
  /// overriding it, because a choice the user made must not silently revert on
  /// the next launch; the settings screen has already said it was not saved.
  static bool _localOnly = false;
  static bool get localOnly => _localOnly;

  static ThemeMode get mode => _mode;
  static String get themeId => _themeId;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _mode = switch (prefs.getString(_modeKey)) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
      _localOnly = prefs.getBool(_localOnlyKey) ?? false;
      final String? stored = prefs.getString(_themeIdKey);
      if (stored != null && ThemeRegistry.all.any((ThemeSpec spec) => spec.id == stored)) {
        _themeId = stored;
      }
    } catch (_) {
      // First run or no storage: keep the default theme and follow the device.
      _mode = ThemeMode.system;
      _themeId = ThemeRegistry.defaultId;
    }
  }

  static Future<void> saveMode(ThemeMode mode) async {
    _mode = mode;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modeKey, mode.name);
    } catch (_) {
      // best-effort; the in-memory value already changed
    }
  }

  /// Takes the theme the admin published as this device's theme.
  ///
  /// The published value is the source of truth; the device copy only exists so
  /// the app still has a palette when the row cannot be read. Before this, the
  /// device default silently overwrote the published theme on every build, so a
  /// theme saved in the panel never reached the app.
  static Future<void> adoptRemoteTheme(String id) async {
    if (_localOnly) return;
    if (!ThemeRegistry.all.any((ThemeSpec spec) => spec.id == id)) return;
    _themeId = id;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeIdKey, id);
    } catch (_) {
      // best-effort: the in-memory value is what the app renders from
    }
  }

  static Future<void> markLocalOnly(bool value) async {
    _localOnly = value;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_localOnlyKey, value);
    } catch (_) {
      // best-effort
    }
  }

  static Future<void> saveThemeId(String id) async {
    if (!ThemeRegistry.all.any((ThemeSpec spec) => spec.id == id)) return;
    _themeId = id;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeIdKey, id);
    } catch (_) {
      // best-effort
    }
  }

  static Future<void> reset() async {
    await saveMode(ThemeMode.system);
    await saveThemeId(ThemeRegistry.defaultId);
  }
}

/// Applies an appearance mode in the one place that has to change it: the
/// palette the app paints with, the provider every screen reads, and the device
/// preference.
///
/// Four screens offer dark mode. Only the settings screen used to save it, so a
/// choice made from «حسابي», «المزيد» or «ملف الكابتن» was gone after the next
/// launch: the switch moved, the theme came back. Every one of them calls this
/// now, so there is no way to change the mode without saving it.
void applyAppearanceMode(
  WidgetRef ref,
  ThemeMode mode, {
  Brightness platformBrightness = Brightness.light,
}) {
  final Brightness resolved = switch (mode) {
    ThemeMode.dark => Brightness.dark,
    ThemeMode.light => Brightness.light,
    ThemeMode.system => platformBrightness,
  };
  ref.read(themeModeProvider.notifier).state = mode;
  AppColors.applyTheme(ThemeRegistry.tokensFor(resolved));
  unawaited(AppearancePreference.saveMode(mode));
  // The mode is part of the appearance the account carries, not only the theme
  // id: a person who sets dark on one phone expects dark on the next one. The
  // write is best-effort and never blocks the repaint — a guest has no row to
  // write, and an offline tap keeps the device copy that was just saved.
  unawaited(ThemeSettings.saveToAccount(ref.read(themeIdProvider), mode));
}

/// Applies the appearance stored on the account, once a person is signed in.
///
/// Called after the session is known (boot) and again when a sign-in completes,
/// because the row belongs to an account and not to the device. Nothing here
/// runs for a guest: with no session there is no row to read.
///
/// An id this build does not know is left alone rather than painted: a newer
/// build may have written it, and the registry's own fallback is what the boot
/// path uses.
Future<void> adoptAccountAppearance(
  WidgetRef ref,
  AccountAppearance appearance, {
  Brightness platformBrightness = Brightness.light,
}) async {
  if (!ThemeRegistry.select(appearance.themeId)) return;
  final Brightness resolved = switch (appearance.mode) {
    ThemeMode.dark => Brightness.dark,
    ThemeMode.light => Brightness.light,
    ThemeMode.system => platformBrightness,
  };
  ref.read(themeIdProvider.notifier).state = appearance.themeId;
  ref.read(themeModeProvider.notifier).state = appearance.mode;
  AppColors.applyTheme(ThemeRegistry.tokensFor(resolved));
  // The account answered, so this device is no longer on a choice that never
  // reached it; the published default may override the device copy again.
  await AppearancePreference.markLocalOnly(false);
  await AppearancePreference.saveThemeId(appearance.themeId);
  await AppearancePreference.saveMode(appearance.mode);
}

/// Text size, device-local like the theme.
///
/// It lived only in a `StateProvider`, so every screen that offered the slider
/// started again at 100% after a restart. Same shape as [AppearancePreference]:
/// a static the providers read at construction, loaded once at boot.
class TextScalePreference {
  TextScalePreference._();

  static const String _key = 'app_text_scale';

  /// The slider's ends. 1.4 is where the layouts stop holding, and the app
  /// clamps to 1.6 when it paints.
  static const double min = 1;
  static const double max = 1.4;

  static double _scale = min;
  static double get scale => _scale;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final double? stored = prefs.getDouble(_key);
      if (stored != null) _scale = stored.clamp(min, max).toDouble();
    } catch (_) {
      // No storage: keep the default size rather than fail the boot.
    }
  }

  static Future<void> save(double value) async {
    _scale = value.clamp(min, max).toDouble();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_key, _scale);
    } catch (_) {
      // best-effort: the in-memory value already changed
    }
  }
}

/// The three ways to render a theme. Labels are the ones the owner reads.
class AppearanceChoices {
  const AppearanceChoices._();

  static const List<({ThemeMode mode, String label, IconData icon})> modes =
      <({ThemeMode mode, String label, IconData icon})>[
    (mode: ThemeMode.light, label: 'فاتح', icon: Icons.light_mode_rounded),
    (mode: ThemeMode.dark, label: 'داكن', icon: Icons.dark_mode_rounded),
    (mode: ThemeMode.system, label: 'حسب النظام', icon: Icons.brightness_auto_rounded),
  ];
}

/// The theme id in use. Changing it repaints the whole app: `main.dart` reads the
/// registry from this and rebuilds both `ThemeData`s.
final StateProvider<String> themeIdProvider =
    StateProvider<String>((ref) => AppearancePreference.themeId);

/// Light / dark / system. `ThemeMode.system` follows the device setting.
final StateProvider<ThemeMode> themeModeProvider =
    StateProvider<ThemeMode>((ref) => AppearancePreference.mode);

/// Accessibility: users can scale text from the account screen; the value is
/// clamped so layouts keep working at 160%. Seeded from the device preference,
/// so a size chosen once survives a restart.
final StateProvider<double> textScaleProvider =
    StateProvider<double>((ref) => TextScalePreference.scale);
