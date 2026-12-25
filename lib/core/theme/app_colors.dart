import 'package:material_ui/material_ui.dart';

import 'theme_tokens.dart';

/// The admin-editable part of the brand: the eight base colours stored in
/// `app_settings.theme`. Shades, tints, borders and gradients are derived from
/// these so one colour change stays consistent across the whole app.
@immutable
class AppPalette {
  const AppPalette({
    required this.primary,
    required this.accent,
    required this.warning,
    required this.danger,
    required this.background,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
  });

  final Color primary;
  final Color accent;
  final Color warning;
  final Color danger;
  final Color background;
  final Color surface;
  final Color textPrimary;
  final Color textSecondary;

  /// Factory defaults — navy brand with an orange call to action.
  static const AppPalette defaults = AppPalette(
    primary: Color(0xFF1B3A5C),
    accent: Color(0xFFFF6B35),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFDC2626),
    background: Color(0xFFF7F9FC),
    surface: Colors.white,
    textPrimary: Color(0xFF1B3A5C),
    textSecondary: Color(0xFF8A94A6),
  );

  /// Primary colour of the pre-navy design. A `theme` row still holding it was
  /// never customised through the dashboard, so `ThemeSettings` ignores that row
  /// and keeps [defaults] (see the fallback note there).
  static const Color legacyPrimary = Color(0xFF12A5DC);

  /// A copy with the user-facing colour choices applied on top of the brand.
  AppPalette copyWith({
    Color? primary,
    Color? accent,
    Color? background,
    Color? surface,
    Color? textPrimary,
    Color? textSecondary,
  }) =>
      AppPalette(
        primary: primary ?? this.primary,
        accent: accent ?? this.accent,
        warning: warning,
        danger: danger,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
      );

  /// True when this palette is the retired one (cyan primary).
  bool get isLegacy => primary.toARGB32() == legacyPrimary.toARGB32();

  /// Detects an old/untouched `app_settings.theme` row: the retired primary
  /// colour, or a legacy font request (`font`/`font_family` = Cairo).
  static bool looksLegacy(Map<String, dynamic> map) {
    final Object? font = map['font_family'] ?? map['font'];
    if (font != null && font.toString().toLowerCase().contains('cairo')) {
      return true;
    }
    final Object? rawPrimary = map['primary'];
    if (rawPrimary == null) return false;
    return _parseHex(rawPrimary.toString())?.toARGB32() ==
        legacyPrimary.toARGB32();
  }

  /// Keys accepted by [AppPalette.fromMap]; also used by the admin settings screen.
  static const List<String> editableKeys = <String>[
    'primary',
    'accent',
    'warning',
    'danger',
    'background',
    'surface',
    'text_primary',
    'text_secondary',
  ];

  /// Arabic labels for the admin screen and docs.
  static const Map<String, String> labels = <String, String>{
    'primary': 'اللون الأساسي',
    'accent': 'لون النجاح',
    'warning': 'لون التحذير',
    'danger': 'لون الخطر/الإلغاء',
    'background': 'خلفية الشاشات',
    'surface': 'خلفية الكروت',
    'text_primary': 'لون النص الأساسي',
    'text_secondary': 'لون النص الثانوي',
  };

  static Color _darken(Color color, double amount) =>
      Color.lerp(color, Colors.black, amount) ?? color;

  static Color _lighten(Color color, double amount) =>
      Color.lerp(color, Colors.white, amount) ?? color;

  Color get primaryDark => _darken(primary, 0.22);
  Color get primaryDeep => _darken(primary, 0.38);
  Color get primarySoft => _lighten(primary, 0.88);

  /// Orange call-to-action derived from the editable accent colour.
  Color get secondary => accent;
  Color get secondaryDark => _darken(accent, 0.16);
  Color get secondarySoft => _lighten(accent, 0.86);

  Color get border => _darken(background, 0.07);
  Color get surfaceMuted => _darken(background, 0.03);

  LinearGradient get primaryGradient => LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[_lighten(primary, 0.14), primary],
      );

  /// Neutral, not brand: a hero block is structure, not an action.
  LinearGradient get headerGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[textPrimary, _darken(textPrimary, 0.10)],
      );

  LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[_lighten(accent, 0.12), accent],
      );

  Map<String, String> toMap() => <String, String>{
        'primary': _hex(primary),
        'accent': _hex(accent),
        'warning': _hex(warning),
        'danger': _hex(danger),
        'background': _hex(background),
        'surface': _hex(surface),
        'text_primary': _hex(textPrimary),
        'text_secondary': _hex(textSecondary),
      };

  /// Reads a partial map (missing/invalid keys keep their default value).
  factory AppPalette.fromMap(Map<String, dynamic> map) {
    Color pick(String key, Color fallback) {
      final Object? raw = map[key];
      if (raw == null) return fallback;
      return _parseHex(raw.toString()) ?? fallback;
    }

    return AppPalette(
      primary: pick('primary', defaults.primary),
      accent: pick('accent', defaults.accent),
      warning: pick('warning', defaults.warning),
      danger: pick('danger', defaults.danger),
      background: pick('background', defaults.background),
      surface: pick('surface', defaults.surface),
      textPrimary: pick('text_primary', defaults.textPrimary),
      textSecondary: pick('text_secondary', defaults.textSecondary),
    );
  }

  static String _hex(Color color) {
    final int value = color.toARGB32() & 0xFFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? _parseHex(String raw) {
    final String cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6 && cleaned.length != 8) return null;
    final int? value = int.tryParse(cleaned, radix: 16);
    if (value == null) return null;
    return Color(cleaned.length == 6 ? 0xFF000000 | value : value);
  }
}

/// Brand colours used across the UI.
///
/// Every value resolves through the active [ThemeTokens]: one of the four themes
/// in [ThemeRegistry], at the brightness that is actually on screen.
///
/// [applyTheme] is called from `TawsellniApp.builder` with the *resolved*
/// brightness, so a device set to `ThemeMode.system` that flips to dark repaints
/// every screen that reads a colour from here — the flag used to be set from the
/// stored mode instead, which left a system-dark phone painting light-mode text
/// on a dark surface.
class AppColors {
  const AppColors._();

  static ThemeTokens _tokens = ThemeRegistry.active.light;

  /// The palette the current screen paints with.
  static ThemeTokens get tokens => _tokens;

  static AppPalette _palette = AppPalette.defaults;

  /// The eight-key view of the active palette, for the screens and the admin row
  /// that still speak [AppPalette].
  static AppPalette get palette => _palette;

  static void applyTheme(ThemeTokens tokens) {
    _tokens = tokens;
    _palette = AppPalette(
      primary: tokens.primary,
      accent: tokens.success,
      warning: tokens.warning,
      danger: tokens.danger,
      background: tokens.background,
      surface: tokens.surface,
      textPrimary: tokens.text,
      textSecondary: tokens.muted,
    );
  }

  /// Whether the palette in use is a dark one.
  static bool get isDark => _tokens.isDark;

  /// Kept for the screens that still say "make it dark": it now swaps in the
  /// active theme's palette for that brightness instead of flipping a flag that
  /// only half the app read.
  static void setDark(bool value) => applyTheme(
        ThemeRegistry.active
            .forBrightness(value ? Brightness.dark : Brightness.light),
      );

  /// Back to the active theme, light.
  static void reset() => setDark(false);

  // ---- brand ----
  static Color get primary => _tokens.primary;
  static Color get primaryDark => _tokens.primaryDark;
  static Color get primaryDeep => _tokens.primaryDeep;
  static Color get primarySoft => _tokens.primarySoft;
  static Color get onPrimary => _tokens.onPrimary;
  static Color get onDanger => _tokens.onDanger;

  /// Status chip fills, re-tinted per brightness. A light-mode wash of a status
  /// colour is a bright patch on a dark card, which is why these are tokens.
  static Color get tint => _tokens.tint;
  static Color get successBg => _tokens.successBg;
  static Color get warningBg => _tokens.warningBg;
  static Color get dangerBg => _tokens.dangerBg;
  static Color get infoBg => _tokens.infoBg;

  /// The old "accent" was the success colour, and the old "secondary" was an
  /// orange call to action. A theme has one call to action — the brand colour —
  /// so `secondary` now resolves to it.
  static Color get accent => _tokens.success;
  static Color get secondary => _tokens.primary;
  static Color get secondaryDark => _tokens.primaryDark;
  static Color get secondarySoft => _tokens.tint;

  static Color get warning => _tokens.warning;
  static Color get danger => _tokens.danger;
  static Color get success => _tokens.success;
  static Color get info => _tokens.info;
  static const Color purple = Color(0xFF7C3AED);

  static Color get background => _tokens.background;
  static Color get surface => _tokens.surface;
  static Color get surfaceMuted => _tokens.surfaceMuted;

  /// The fills a no-photo tile may sit on, taken from the active theme rather
  /// than mixed here: the brand's tint and the two calm status backgrounds.
  ///
  /// All three are pale in a light theme and deep in a dark one, so
  /// [AppColors.primary] reads on every one of them in both brightnesses, and
  /// none of them is `surfaceMuted` — the neutral grey of a disabled control is
  /// exactly what a customer reads as a broken image.
  static List<Color> get photoTints =>
      <Color>[_tokens.tint, _tokens.successBg, _tokens.infoBg];

  /// Which tint a name gets.
  ///
  /// Deterministic on the name, so a dish keeps its tile across builds, devices
  /// and screens: a grid that reshuffled its colours on every open would look
  /// like noise instead of a system.
  static Color photoTintFor(String seed) {
    final List<Color> tints = photoTints;
    int hash = 0;
    for (final int unit in seed.trim().codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return tints[hash % tints.length];
  }

  static Color get border => _tokens.border;
  static Color get inputBorder => _tokens.inputBorder;

  /// The brief's old fixed border. Kept as an alias so screens that asked for a
  /// "neutral" hairline now get the theme's own.
  static Color get lightBorder => _tokens.border;

  static Color get textPrimary => _tokens.text;

  /// The three text steps, by role: title, body, note.
  ///
  /// `textTitle` is the old `textPrimary` under a name that says what it is for;
  /// both exist because half the app still asks for the primary colour.
  static Color get textTitle => _tokens.text;
  static Color get textBody => _tokens.textBody;
  static Color get textSecondary => _tokens.muted;
  static Color get textTertiary => _tokens.textTertiary;

  /// Fill and label for a disabled control.
  ///
  /// A disabled primary button used to fill itself with [border] and keep
  /// [onPrimary] text, which is 1.5:1 in dark mode: the hairline colour is not
  /// a control fill. These are the two tokens it needs instead.
  static Color get disabledFill =>
      Color.lerp(_tokens.border, _tokens.surface, 0.6)!;
  static Color get disabledText => _tokens.muted;
  static Color get textOnPrimary => _tokens.onPrimary;

  // ---- Ride tier semantics: داخل الحي / بين الأحياء / بين المحافظات ----
  // Green / blue / amber in every theme, re-tinted per brightness, so a tier
  // chip never turns into a bright patch on a dark card.
  static Color get intraBg => _tokens.successBg;
  static Color get intraFg => _tokens.success;
  static Color get interBg => _tokens.infoBg;
  static Color get interFg => _tokens.info;
  static Color get travelBg => _tokens.warningBg;
  static Color get travelFg => _tokens.warning;

  // ---- Admin dashboard dark theme (the Flutter admin shell; unchanged) ----
  static const Color adminBg = Color(0xFF0F1729);
  static const Color adminSurface = Color(0xFF1E293B);
  static const Color adminBorder = Color(0xFF334155);
  static const Color adminAccent = Color(0xFF3B82F6);
  static const Color adminTextPrimary = Color(0xFFE8EEF7);
  static const Color adminTextSecondary = Color(0xFF94A3B8);

  static LinearGradient get primaryGradient => LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[Color.lerp(primary, Colors.white, 0.14)!, primary],
      );

  /// Neutral, not brand: see [ThemeTokens.hero].
  static LinearGradient get headerGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[hero, Color.lerp(hero, Colors.black, 0.10)!],
      );

  static Color get hero => _tokens.hero;
  static Color get onHero => _tokens.onHero;

  static LinearGradient get secondaryGradient => LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[Color.lerp(primary, Colors.white, 0.12)!, primary],
      );

  static LinearGradient get adminGradient => const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[Color(0xFF1E3A8A), Color(0xFF0F1729)],
      );

  static LinearGradient get cardSheen => LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[
          primary.withValues(alpha: 0.08),
          const Color(0x00000000)
        ],
      );
}
