import 'package:material_ui/material_ui.dart';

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
    return _parseHex(rawPrimary.toString())?.toARGB32() == legacyPrimary.toARGB32();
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

  LinearGradient get headerGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[_lighten(primary, 0.06), _darken(primary, 0.18)],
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

/// Brand colours used across the UI. Every value resolves through the active
/// [AppPalette], which [ThemeSettings] replaces at startup when the admin has
/// customised the colours in `app_settings`.
///
/// Fixed semantics (success / tier / admin dark) never change with the palette:
/// a trip tier must read the same green/blue/orange on every install.
class AppColors {
  const AppColors._();

  static AppPalette _palette = AppPalette.defaults;

  /// Whether the user-facing dark theme is active. Screens read colours through
  /// the getters below, so flipping this repaints the whole app.
  static bool _dark = false;

  static bool get isDark => _dark;

  static void setDark(bool value) {
    if (_dark == value) return;
    _dark = value;
  }

  /// Local colour choices (Settings → المظهر), layered over the brand palette.
  /// Kept separate from [_palette] so re-applying the remote theme never eats a
  /// user choice and a user choice never compounds on itself.
  static Color? _accentOverride;
  static Color? _backgroundOverride;

  static Color get _effectivePrimary => _accentOverride ?? _palette.primary;
  static Color get _effectiveBackground => _backgroundOverride ?? _palette.background;

  static void setOverrides({Color? accent, Color? background}) {
    _accentOverride = accent;
    _backgroundOverride = background;
  }

  static AppPalette get palette => _palette;

  static void apply(AppPalette palette) => _palette = palette;

  static void reset() {
    _palette = AppPalette.defaults;
    _dark = false;
    _accentOverride = null;
    _backgroundOverride = null;
  }

  static const Color darkPrimary = Color(0xFF3FC4F0);

  static Color get primary => _dark ? darkPrimary : _effectivePrimary;
  static Color get primaryDark => _dark ? darkPrimary : _palette.copyWith(primary: _effectivePrimary).primaryDark;
  static Color get primaryDeep => _dark ? darkPrimary : _palette.copyWith(primary: _effectivePrimary).primaryDeep;
  static Color get primarySoft => _dark ? primarySoftDark : _palette.copyWith(primary: _effectivePrimary).primarySoft;

  static Color get accent => _palette.accent;

  /// Orange call-to-action (the brief's "secondary").
  static Color get secondary => _palette.secondary;
  static Color get secondaryDark => _palette.secondaryDark;
  static Color get secondarySoft => _palette.secondarySoft;

  static Color get warning => _palette.warning;
  static Color get danger => _palette.danger;

  static const Color success = Color(0xFF22C55E);
  static const Color purple = Color(0xFF7C3AED);
  static const Color info = Color(0xFF3B82F6);

  static Color get background => _dark ? darkBackground : _effectiveBackground;
  static Color get surface => _dark ? darkSurface : _palette.surface;
  static Color get surfaceMuted =>
      _dark ? darkSurfaceMuted : _palette.copyWith(background: _effectiveBackground).surfaceMuted;
  static Color get border =>
      _dark ? darkBorder : _palette.copyWith(background: _effectiveBackground).border;

  /// The brief's fixed border (#E6EBF2) for surfaces that must not tint with
  /// the palette (admin tables, cards on white).
  static const Color lightBorder = Color(0xFFE6EBF2);

  static Color get textPrimary => _dark ? darkTextPrimary : _palette.textPrimary;
  static Color get textSecondary => _dark ? darkTextSecondary : _palette.textSecondary;
  static const Color textTertiary = Color(0xFFC3CBD8);
  static const Color textOnPrimary = Colors.white;

  // ---- Ride tier semantics: داخل الحي / بين الأحياء / بين المحافظات ----
  static const Color intraBg = Color(0xFFE7F8EF);
  static const Color intraFg = Color(0xFF15803D);
  static const Color interBg = Color(0xFFE8F0FE);
  static const Color interFg = Color(0xFF1E40AF);
  static const Color travelBg = Color(0xFFFFF0E9);
  static const Color travelFg = Color(0xFFC2410C);

  // ---- Admin dashboard dark theme (admin-only; the rider app stays light) ----
  static const Color adminBg = Color(0xFF0F1729);
  static const Color adminSurface = Color(0xFF1E293B);
  static const Color adminBorder = Color(0xFF334155);
  static const Color adminAccent = Color(0xFF3B82F6);
  static const Color adminTextPrimary = Color(0xFFE8EEF7);
  static const Color adminTextSecondary = Color(0xFF94A3B8);

  // ---- App dark mode (kept for the existing user-facing toggle) ----
  static const Color darkBackground = Color(0xFF0B1620);
  static const Color darkSurface = Color(0xFF13212C);
  static const Color darkSurfaceMuted = Color(0xFF1B2C39);
  static const Color darkBorder = Color(0xFF243544);
  static const Color darkTextPrimary = Color(0xFFF2F7FA);
  static const Color darkTextSecondary = Color(0xFF9DB1BF);
  static const Color primarySoftDark = Color(0xFF10394A);

  static LinearGradient get primaryGradient => _palette.primaryGradient;

  static LinearGradient get headerGradient => _palette.headerGradient;

  static LinearGradient get secondaryGradient => _palette.accentGradient;

  static LinearGradient get adminGradient => const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[Color(0xFF1E3A8A), Color(0xFF0F1729)],
      );

  static const LinearGradient cardSheen = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: <Color>[Color(0x142BC3F2), Color(0x00000000)],
  );
}
