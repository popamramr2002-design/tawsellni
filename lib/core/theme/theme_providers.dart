import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';


/// Device-local appearance: light / dark / system plus the two colour choices.
///
/// It lives next to the language preference (device, not account): a rider who
/// likes a violet accent on their own phone must not repaint the account's app
/// on everyone else's. The choice used to live only in a `StateProvider`, so it
/// was lost on every restart — which is why the dark switch looked like it
/// "did nothing".
class AppearancePreference {
  AppearancePreference._();

  static const String _modeKey = 'app_theme_mode';
  static const String _accentKey = 'app_accent';
  static const String _backgroundKey = 'app_background';

  static ThemeMode _mode = ThemeMode.light;
  static Color? _accent;
  static Color? _background;

  static ThemeMode get mode => _mode;
  static Color? get accent => _accent;
  static Color? get background => _background;

  static Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _mode = switch (prefs.getString(_modeKey)) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
      _accent = _parse(prefs.getString(_accentKey));
      _background = _parse(prefs.getString(_backgroundKey));
    } catch (_) {
      // First run or no storage: keep the brand look.
      _mode = ThemeMode.light;
      _accent = null;
      _background = null;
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

  static Future<void> saveAccent(Color? color) async {
    _accent = color;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (color == null) {
        await prefs.remove(_accentKey);
      } else {
        await prefs.setString(_accentKey, _hex(color));
      }
    } catch (_) {
      // best-effort
    }
  }

  static Future<void> saveBackground(Color? color) async {
    _background = color;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (color == null) {
        await prefs.remove(_backgroundKey);
      } else {
        await prefs.setString(_backgroundKey, _hex(color));
      }
    } catch (_) {
      // best-effort
    }
  }

  static Future<void> reset() async {
    await saveMode(ThemeMode.light);
    await saveAccent(null);
    await saveBackground(null);
  }

  static String _hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static Color? _parse(String? raw) {
    final String cleaned = (raw ?? '').trim().replaceFirst('#', '');
    if (cleaned.length != 6) return null;
    final int? value = int.tryParse(cleaned, radix: 16);
    return value == null ? null : Color(0xFF000000 | value);
  }
}

/// One offered colour in Settings → المظهر.
@immutable
class AppearanceSwatch {
  const AppearanceSwatch(this.name, this.color);

  final String name;
  final Color color;
}

/// The colours a rider may choose. `null` means "the brand default".
class AppearanceChoices {
  const AppearanceChoices._();

  static const List<AppearanceSwatch> accents = <AppearanceSwatch>[
    AppearanceSwatch('كحلي', Color(0xFF1B3A5C)),
    AppearanceSwatch('تركواز', Color(0xFF0F766E)),
    AppearanceSwatch('بنفسجي', Color(0xFF6C2BD9)),
    AppearanceSwatch('عنابي', Color(0xFF9F1239)),
    AppearanceSwatch('نيلي', Color(0xFF1E40AF)),
  ];

  static const List<AppearanceSwatch> backgrounds = <AppearanceSwatch>[
    AppearanceSwatch('فاتح', Color(0xFFF7F9FC)),
    AppearanceSwatch('أبيض', Color(0xFFFFFFFF)),
    AppearanceSwatch('دافئ', Color(0xFFFBF7F2)),
    AppearanceSwatch('رمادي', Color(0xFFEDF1F6)),
  ];

  static const List<({ThemeMode mode, String label, IconData icon})> modes =
      <({ThemeMode mode, String label, IconData icon})>[
    (mode: ThemeMode.light, label: 'فاتح', icon: Icons.light_mode_rounded),
    (mode: ThemeMode.dark, label: 'داكن', icon: Icons.dark_mode_rounded),
    (mode: ThemeMode.system, label: 'حسب النظام', icon: Icons.brightness_auto_rounded),
  ];
}

/// Dark mode is optional (light is the brand default) and never blocks the app.
final StateProvider<ThemeMode> themeModeProvider =
    StateProvider<ThemeMode>((ref) => AppearancePreference.mode);

/// `null` keeps the brand accent.
final StateProvider<Color?> accentColorProvider =
    StateProvider<Color?>((ref) => AppearancePreference.accent);

/// `null` keeps the brand background.
final StateProvider<Color?> backgroundColorProvider =
    StateProvider<Color?>((ref) => AppearancePreference.background);

/// Accessibility: users can scale text from the profile screen; the value is clamped
/// so layouts keep working at 160%.
final StateProvider<double> textScaleProvider = StateProvider<double>((ref) => 1);
