import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// One complete palette: every colour a screen may paint, for **one** brightness
/// of **one** theme.
///
/// A theme is data, not code. Nothing about a palette lives inside a widget, so
/// adding a fifth theme is one [ThemeSpec] entry and one row in the picker, and
/// switching a theme never touches a screen.
///
/// Every value here is measured, not eyeballed: `test/theme_registry_test.dart`
/// asserts that body text clears 7:1 on its surface, that muted text, the brand
/// colour and all three status colours clear 4.5:1 on both the surface and their
/// own tint, in both brightnesses of all four themes.
@immutable
class ThemeTokens {
  const ThemeTokens({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.surface,
    required this.background,
    required this.text,
    required this.muted,
    required this.success,
    required this.warning,
    required this.danger,
    required this.onDanger,
    required this.info,
    required this.border,
    required this.tint,
    required this.successBg,
    required this.warningBg,
    required this.dangerBg,
    required this.infoBg,
  });

  /// Which brightness this palette is for. The derived shades below flip
  /// direction on it: "darker primary" is wrong on a dark surface.
  final Brightness brightness;

  /// The brand colour: buttons, active states, icons, links.
  final Color primary;

  /// Text and icons painted *on* [primary] (filled buttons).
  final Color onPrimary;

  /// Cards, sheets, the app bar — always lighter than [background] in light mode
  /// and lighter than it in dark mode too, so the hierarchy never inverts.
  final Color surface;

  /// The page behind the cards.
  final Color background;

  /// Primary body text.
  final Color text;

  /// Secondary text: greeting, address hint, card subtitles, captions.
  final Color muted;

  final Color success;
  final Color warning;

  /// Error colour: a true red in light mode, a soft salmon in dark (a saturated
  /// red on near-black vibrates and reads as an alarm even in a passive chip).
  final Color danger;

  /// Text and icons on a filled [danger] chip. White in light mode; the theme's
  /// own dark neutral in dark mode.
  final Color onDanger;

  final Color info;

  /// Hairline around cards, inputs and dividers.
  final Color border;

  /// The brand colour at ~12% over [surface]: icon tiles, the live-order card.
  final Color tint;

  /// Status chip fills. They are tokens rather than `success.withValues(...)`
  /// because the light chip fills must not survive into dark mode — a 12%
  /// wash of a light-mode green is a bright patch on a dark card.
  final Color successBg;
  final Color warningBg;
  final Color dangerBg;
  final Color infoBg;

  bool get isDark => brightness == Brightness.dark;

  /// A deeper brand colour for text on the tint. In dark mode "deeper" means
  /// lighter: the primary is already light there.
  Color get primaryDark =>
      Color.lerp(primary, isDark ? Colors.white : Colors.black, isDark ? 0.16 : 0.22)!;

  Color get primaryDeep =>
      Color.lerp(primary, isDark ? Colors.white : Colors.black, isDark ? 0.30 : 0.38)!;

  /// Alias kept for the screens that read the old name.
  Color get primarySoft => tint;

  /// Input fills and unselected tracks: a half step between background and
  /// surface.
  Color get surfaceMuted => isDark
      ? Color.lerp(surface, Colors.white, 0.06)!
      : Color.lerp(background, Colors.black, 0.03)!;

  /// Chevrons and other "barely there" marks.
  Color get textTertiary => Color.lerp(muted, surface, 0.45)!;

  /// The tint the card shadow is painted with. Shadows are invisible on dark
  /// surfaces, so dark themes lean on [border] instead.
  Color get shadowTint => isDark ? Colors.black : primary;

  ThemeTokens copyWith({
    Brightness? brightness,
    Color? primary,
    Color? onPrimary,
    Color? surface,
    Color? background,
    Color? text,
    Color? muted,
    Color? success,
    Color? warning,
    Color? danger,
    Color? onDanger,
    Color? info,
    Color? border,
    Color? tint,
    Color? successBg,
    Color? warningBg,
    Color? dangerBg,
    Color? infoBg,
  }) =>
      ThemeTokens(
        brightness: brightness ?? this.brightness,
        primary: primary ?? this.primary,
        onPrimary: onPrimary ?? this.onPrimary,
        surface: surface ?? this.surface,
        background: background ?? this.background,
        text: text ?? this.text,
        muted: muted ?? this.muted,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        onDanger: onDanger ?? this.onDanger,
        info: info ?? this.info,
        border: border ?? this.border,
        tint: tint ?? this.tint,
        successBg: successBg ?? this.successBg,
        warningBg: warningBg ?? this.warningBg,
        dangerBg: dangerBg ?? this.dangerBg,
        infoBg: infoBg ?? this.infoBg,
      );
}

/// One named theme: an id the settings row stores, an Arabic name the owner
/// reads, and the two brightnesses it ships.
@immutable
class ThemeSpec {
  const ThemeSpec({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.light,
    required this.dark,
  });

  /// Stable key written to `app_settings.theme -> theme_id` and to the device.
  /// Never localise it and never rename it: it is what a stored choice points at.
  final String id;
  final String nameAr;
  final String nameEn;
  final ThemeTokens light;
  final ThemeTokens dark;

  ThemeTokens forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The colour the picker shows as this theme's face.
  Color get swatch => light.primary;
}

/// The four themes the app ships, in the order the picker shows them.
///
/// Mocha is the owner's choice for the default (`defaultId`). Everything reads
/// through [tokensFor] so a screen never names a theme directly.
class ThemeRegistry {
  const ThemeRegistry._();

  static const String defaultId = 'mocha';

  static const ThemeTokens _oliveLight = ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF46542A),
    onPrimary: Color(0xFFFBFAF3),
    surface: Color(0xFFFBFAF4),
    background: Color(0xFFEDEBDE),
    text: Color(0xFF23271A),
    muted: Color(0xFF5D6349),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF7E5209),
    danger: Color(0xFFA32C22),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1E40AF),
    border: Color(0xFFE0DFCF),
    tint: Color(0xFFE5E6DC),
    successBg: Color(0xFFE0E9E0),
    warningBg: Color(0xFFECE6D8),
    dangerBg: Color(0xFFF0E1DB),
    infoBg: Color(0xFFE0E4EC),
  );

  static const ThemeTokens _oliveDark = ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFC8D39B),
    onPrimary: Color(0xFF1A1F0E),
    surface: Color(0xFF1C1E15),
    background: Color(0xFF101107),
    text: Color(0xFFE9E8DC),
    muted: Color(0xFFA9AD97),
    success: Color(0xFF7FD3A6),
    warning: Color(0xFFE3B463),
    danger: Color(0xFFF09A90),
    onDanger: Color(0xFF1A1F0E),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF2E3223),
    tint: Color(0xFF313425),
    successBg: Color(0xFF283426),
    warningBg: Color(0xFF34301E),
    dangerBg: Color(0xFF352D24),
    infoBg: Color(0xFF2B3130),
  );

  static const ThemeTokens _aubergineLight = ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF4C2A4A),
    onPrimary: Color(0xFFFBF6FA),
    surface: Color(0xFFFCFAFB),
    background: Color(0xFFF0EAEF),
    text: Color(0xFF241B22),
    muted: Color(0xFF63515E),
    success: Color(0xFF1F6B4E),
    warning: Color(0xFF8A5510),
    danger: Color(0xFFB3261E),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1E40AF),
    border: Color(0xFFE7DEE5),
    tint: Color(0xFFE7E1E6),
    successBg: Color(0xFFE1E9E6),
    warningBg: Color(0xFFEEE6DF),
    dangerBg: Color(0xFFF3E1E0),
    infoBg: Color(0xFFE1E4F2),
  );

  static const ThemeTokens _aubergineDark = ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFDCA9D5),
    onPrimary: Color(0xFF2A1228),
    surface: Color(0xFF201A1F),
    background: Color(0xFF130E12),
    text: Color(0xFFF0E8EE),
    muted: Color(0xFFB3A2AD),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE3B267),
    danger: Color(0xFFF49A93),
    onDanger: Color(0xFF2A1228),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF332A31),
    tint: Color(0xFF372B35),
    successBg: Color(0xFF2B302F),
    warningBg: Color(0xFF372C28),
    dangerBg: Color(0xFF39292D),
    infoBg: Color(0xFF2F2D39),
  );

  static const ThemeTokens _mochaLight = ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF52382A),
    onPrimary: Color(0xFFFDF9F4),
    surface: Color(0xFFFDFBF7),
    background: Color(0xFFF1EBE0),
    text: Color(0xFF241C16),
    muted: Color(0xFF6A5A4C),
    success: Color(0xFF1F6B4E),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1E40AF),
    border: Color(0xFFE8DFD2),
    tint: Color(0xFFE8E4DE),
    successBg: Color(0xFFE2EAE3),
    warningBg: Color(0xFFEFE8DB),
    dangerBg: Color(0xFFF3E0DE),
    infoBg: Color(0xFFE2E5EE),
  );

  static const ThemeTokens _mochaDark = ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFDDB694),
    onPrimary: Color(0xFF2A1C12),
    surface: Color(0xFF201A15),
    background: Color(0xFF120E0A),
    text: Color(0xFFEFE7DE),
    muted: Color(0xFFB7A695),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF2A1210),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF33291F),
    tint: Color(0xFF372D24),
    successBg: Color(0xFF2B3027),
    warningBg: Color(0xFF382D1F),
    dangerBg: Color(0xFF392924),
    infoBg: Color(0xFF2F2D30),
  );

  static const ThemeTokens _stoneLight = ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF34404A),
    onPrimary: Color(0xFFF7F9FA),
    surface: Color(0xFFFAFBFB),
    background: Color(0xFFEAEEEF),
    text: Color(0xFF1B2124),
    muted: Color(0xFF586569),
    success: Color(0xFF1B6B4A),
    warning: Color(0xFF8A5510),
    danger: Color(0xFFA82A21),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1E40AF),
    border: Color(0xFFDEE4E6),
    tint: Color(0xFFE2E5E6),
    successBg: Color(0xFFDFEAE6),
    warningBg: Color(0xFFEDE7DF),
    dangerBg: Color(0xFFF0E2E1),
    infoBg: Color(0xFFE0E5F2),
  );

  static const ThemeTokens _stoneDark = ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFA9C2CE),
    onPrimary: Color(0xFF10191D),
    surface: Color(0xFF191E20),
    background: Color(0xFF0C0F11),
    text: Color(0xFFE6EAEC),
    muted: Color(0xFFA2AEB3),
    success: Color(0xFF78CFA6),
    warning: Color(0xFFE2B267),
    danger: Color(0xFFF09A92),
    onDanger: Color(0xFF10191D),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF293134),
    tint: Color(0xFF2A3235),
    successBg: Color(0xFF243330),
    warningBg: Color(0xFF313029),
    dangerBg: Color(0xFF332D2E),
    infoBg: Color(0xFF29313A),
  );

  static const ThemeSpec olive = ThemeSpec(
    id: 'olive',
    nameAr: 'زيتون هادئ',
    nameEn: 'Calm Olive',
    light: _oliveLight,
    dark: _oliveDark,
  );

  static const ThemeSpec aubergine = ThemeSpec(
    id: 'aubergine',
    nameAr: 'ليل أرجواني',
    nameEn: 'Aubergine Night',
    light: _aubergineLight,
    dark: _aubergineDark,
  );

  static const ThemeSpec mocha = ThemeSpec(
    id: 'mocha',
    nameAr: 'موكا دافئة',
    nameEn: 'Warm Mocha',
    light: _mochaLight,
    dark: _mochaDark,
  );

  static const ThemeSpec stone = ThemeSpec(
    id: 'stone',
    nameAr: 'حجر بارد',
    nameEn: 'Cool Stone',
    light: _stoneLight,
    dark: _stoneDark,
  );

  /// Picker order: the default first, then the rest as they were shown.
  static const List<ThemeSpec> all = <ThemeSpec>[mocha, olive, aubergine, stone];

  /// The id every fallback lands on: the owner's pick.
  static String _activeId = defaultId;

  static String get activeId => _activeId;

  static ThemeSpec get active => byId(_activeId);

  /// Unknown or missing ids resolve to the default rather than throwing: a
  /// theme id can arrive from a row written by a newer build.
  static ThemeSpec byId(String? id) {
    for (final ThemeSpec spec in all) {
      if (spec.id == id) return spec;
    }
    return all.first;
  }

  /// Returns false for an unknown id so a caller can fall back explicitly.
  static bool select(String? id) {
    final ThemeSpec? match = id == null
        ? null
        : all.where((ThemeSpec spec) => spec.id == id).firstOrNull;
    _activeId = match?.id ?? defaultId;
    return match != null;
  }

  static ThemeTokens tokensFor(Brightness brightness) => active.forBrightness(brightness);
}

/// WCAG 2.1 relative contrast between two opaque colours.
///
/// Lives next to the tokens so the app, the admin preview and the test all
/// measure with the same formula.
double contrastRatio(Color a, Color b) {
  final double la = _relativeLuminance(a);
  final double lb = _relativeLuminance(b);
  final double hi = la > lb ? la : lb;
  final double lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

double _relativeLuminance(Color color) {
  double channel(double value) =>
      value <= 0.03928 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
}
