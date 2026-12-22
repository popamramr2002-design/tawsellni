import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// Accessibility: users can scale text from the profile screen; the value is clamped
/// so layouts keep working at 160%.
final StateProvider<double> textScaleProvider = StateProvider<double>((ref) => 1);
