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
    required this.hero,
    required this.onHero,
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

  /// A neutral near-black block: the splash, the drawers and the hero strips
  /// that used to be painted in the brand colour. Keeping those neutral is what
  /// lets the accent mean "this is the action" instead of "this is the app".
  final Color hero;

  /// Text and icons on [hero].
  final Color onHero;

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

  /// The outline of a text field.
  ///
  /// [border] is a hairline for card edges and dividers; drawn around an input
  /// it disappears on a white card, and a field with no outline and a white
  /// fill does not read as something you can type in. One step toward [muted]
  /// is enough to see the box without shouting.
  Color get inputBorder => Color.lerp(border, muted, isDark ? 0.55 : 0.45)!;

  /// Chevrons and other "barely there" marks.
  // 0.45 toward the surface put it at 3.2-3.7:1 in dark mode, under the 4.5:1
  // floor for body text. 0.2 keeps the step below muted and clears the floor.
  Color get textTertiary => Color.lerp(muted, surface, 0.2)!;

  /// Body text: one deliberate step lighter than [text] and darker than [muted].
  ///
  /// Three steps, not two: a title, the copy under it, and a note. Before this
  /// the app had `text` and `muted`, so a heading and the sentence under it were
  /// the same colour and the eye had nothing to land on.
  Color get textBody => Color.lerp(text, muted, 0.45)!;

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
    Color? hero,
    Color? onHero,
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
        hero: hero ?? this.hero,
        onHero: onHero ?? this.onHero,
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

/// Which neutral the surfaces are built from.
///
/// This is the "direction" the owner picks between. The four theme ids are
/// accents on top of it, so a direction repaints every surface and a theme
/// changes only the one colour that carries action.
enum NeutralFamily {
  /// Warm paper: the cream page the brand started on.
  warm,

  /// Cool stone: a neutral grey page with the same accents.
  cool,
}


const Map<String, ThemeTokens> _warmLight = <String, ThemeTokens>{
  'green': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF1A6B49),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF1F4EF),
    text: Color(0xFF131A16),
    muted: Color(0xFF55605A),
    success: Color(0xFF156B45),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE2E7E2),
    tint: Color(0xFFE7EFEA),
    successBg: Color(0xFFE3F0E8),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF0F1A14),
    onHero: Color(0xFFFFFFFF),
  ),
  'mocha': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF6B4A32),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF4EFE7),
    text: Color(0xFF191512),
    muted: Color(0xFF56504A),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE3DBD0),
    tint: Color(0xFFEAE6E2),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF221D19),
    onHero: Color(0xFFFFFFFF),
  ),
  'olive': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF465A28),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF4EFE7),
    text: Color(0xFF191512),
    muted: Color(0xFF56504A),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE3DBD0),
    tint: Color(0xFFE5E8E1),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF221D19),
    onHero: Color(0xFFFFFFFF),
  ),
  'aubergine': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF4B2C56),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF4EFE7),
    text: Color(0xFF191512),
    muted: Color(0xFF56504A),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE3DBD0),
    tint: Color(0xFFE6E1E7),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF221D19),
    onHero: Color(0xFFFFFFFF),
  ),
  'stone': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF2F4A63),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF4EFE7),
    text: Color(0xFF191512),
    muted: Color(0xFF56504A),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE3DBD0),
    tint: Color(0xFFE2E6E9),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF221D19),
    onHero: Color(0xFFFFFFFF),
  ),
};

const Map<String, ThemeTokens> _warmDark = <String, ThemeTokens>{
  'green': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFF57C596),
    onPrimary: Color(0xFF08130D),
    surface: Color(0xFF121B16),
    background: Color(0xFF080D0A),
    text: Color(0xFFE8F0EA),
    muted: Color(0xFFA9B8AE),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF26332B),
    tint: Color(0xFF1B2A22),
    successBg: Color(0xFF1D332A),
    warningBg: Color(0xFF332E22),
    dangerBg: Color(0xFF332427),
    infoBg: Color(0xFF1E2A36),
    hero: Color(0xFF070C09),
    onHero: Color(0xFFE8F0EA),
  ),
  'mocha': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFD8B491),
    onPrimary: Color(0xFF0B0908),
    surface: Color(0xFF1C1916),
    background: Color(0xFF0B0908),
    text: Color(0xFFF3EEE8),
    muted: Color(0xFFB3AAA0),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0B0908),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF352F28),
    tint: Color(0xFF3E352C),
    successBg: Color(0xFF303E33),
    warningBg: Color(0xFF443826),
    dangerBg: Color(0xFF43302C),
    infoBg: Color(0xFF33363E),
    hero: Color(0xFF0D0B0A),
    onHero: Color(0xFFF3EEE8),
  ),
  'olive': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFC6D39B),
    onPrimary: Color(0xFF0B0908),
    surface: Color(0xFF1C1916),
    background: Color(0xFF0B0908),
    text: Color(0xFFF3EEE8),
    muted: Color(0xFFB3AAA0),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0B0908),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF352F28),
    tint: Color(0xFF3B3A2E),
    successBg: Color(0xFF303E33),
    warningBg: Color(0xFF443826),
    dangerBg: Color(0xFF43302C),
    infoBg: Color(0xFF33363E),
    hero: Color(0xFF0D0B0A),
    onHero: Color(0xFFF3EEE8),
  ),
  'aubergine': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFD3B4DE),
    onPrimary: Color(0xFF0B0908),
    surface: Color(0xFF1C1916),
    background: Color(0xFF0B0908),
    text: Color(0xFFF3EEE8),
    muted: Color(0xFFB3AAA0),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0B0908),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF352F28),
    tint: Color(0xFF3D353A),
    successBg: Color(0xFF303E33),
    warningBg: Color(0xFF443826),
    dangerBg: Color(0xFF43302C),
    infoBg: Color(0xFF33363E),
    hero: Color(0xFF0D0B0A),
    onHero: Color(0xFFF3EEE8),
  ),
  'stone': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFA9C6DE),
    onPrimary: Color(0xFF0B0908),
    surface: Color(0xFF1C1916),
    background: Color(0xFF0B0908),
    text: Color(0xFFF3EEE8),
    muted: Color(0xFFB3AAA0),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0B0908),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF352F28),
    tint: Color(0xFF35383A),
    successBg: Color(0xFF303E33),
    warningBg: Color(0xFF443826),
    dangerBg: Color(0xFF43302C),
    infoBg: Color(0xFF33363E),
    hero: Color(0xFF0D0B0A),
    onHero: Color(0xFFF3EEE8),
  ),
};

const Map<String, ThemeTokens> _coolLight = <String, ThemeTokens>{
  'green': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF1A6B49),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF2F5F7),
    text: Color(0xFF101617),
    muted: Color(0xFF54606A),
    success: Color(0xFF156B45),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFE1E6EA),
    tint: Color(0xFFE6F0EB),
    successBg: Color(0xFFE3F0E8),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF0D1418),
    onHero: Color(0xFFFFFFFF),
  ),
  'mocha': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF6B4A32),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF1F4F6),
    text: Color(0xFF14191D),
    muted: Color(0xFF4E5A63),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFDBE2E6),
    tint: Color(0xFFEAE6E2),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF1B2226),
    onHero: Color(0xFFFFFFFF),
  ),
  'olive': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF465A28),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF1F4F6),
    text: Color(0xFF14191D),
    muted: Color(0xFF4E5A63),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFDBE2E6),
    tint: Color(0xFFE5E8E1),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF1B2226),
    onHero: Color(0xFFFFFFFF),
  ),
  'aubergine': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF4B2C56),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF1F4F6),
    text: Color(0xFF14191D),
    muted: Color(0xFF4E5A63),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFDBE2E6),
    tint: Color(0xFFE6E1E7),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF1B2226),
    onHero: Color(0xFFFFFFFF),
  ),
  'stone': ThemeTokens(
    brightness: Brightness.light,
    primary: Color(0xFF2F4A63),
    onPrimary: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    background: Color(0xFFF1F4F6),
    text: Color(0xFF14191D),
    muted: Color(0xFF4E5A63),
    success: Color(0xFF1E6B4A),
    warning: Color(0xFF8A5A0B),
    danger: Color(0xFFA81E28),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4E89),
    border: Color(0xFFDBE2E6),
    tint: Color(0xFFE2E6E9),
    successBg: Color(0xFFE4EDE9),
    warningBg: Color(0xFFF1EBE2),
    dangerBg: Color(0xFFF6E8EA),
    infoBg: Color(0xFFE8EDF3),
    hero: Color(0xFF1B2226),
    onHero: Color(0xFFFFFFFF),
  ),
};

const Map<String, ThemeTokens> _coolDark = <String, ThemeTokens>{
  'green': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFF57C596),
    onPrimary: Color(0xFF08130D),
    surface: Color(0xFF111A1D),
    background: Color(0xFF080D10),
    text: Color(0xFFE8F0EA),
    muted: Color(0xFFA9B8AE),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF24313A),
    tint: Color(0xFF182A24),
    successBg: Color(0xFF1D332A),
    warningBg: Color(0xFF332E22),
    dangerBg: Color(0xFF332427),
    infoBg: Color(0xFF1E2A36),
    hero: Color(0xFF070C09),
    onHero: Color(0xFFE8F0EA),
  ),
  'mocha': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFD8B491),
    onPrimary: Color(0xFF0A0E11),
    surface: Color(0xFF181D21),
    background: Color(0xFF0A0E11),
    text: Color(0xFFE9EEF1),
    muted: Color(0xFFA7B2B9),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF2A3136),
    tint: Color(0xFF3B3835),
    successBg: Color(0xFF2D413C),
    warningBg: Color(0xFF413B2F),
    dangerBg: Color(0xFF3F3335),
    infoBg: Color(0xFF303948),
    hero: Color(0xFF0B0F12),
    onHero: Color(0xFFE9EEF1),
  ),
  'olive': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFC6D39B),
    onPrimary: Color(0xFF0A0E11),
    surface: Color(0xFF181D21),
    background: Color(0xFF0A0E11),
    text: Color(0xFFE9EEF1),
    muted: Color(0xFFA7B2B9),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF2A3136),
    tint: Color(0xFF373E37),
    successBg: Color(0xFF2D413C),
    warningBg: Color(0xFF413B2F),
    dangerBg: Color(0xFF3F3335),
    infoBg: Color(0xFF303948),
    hero: Color(0xFF0B0F12),
    onHero: Color(0xFFE9EEF1),
  ),
  'aubergine': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFD3B4DE),
    onPrimary: Color(0xFF0A0E11),
    surface: Color(0xFF181D21),
    background: Color(0xFF0A0E11),
    text: Color(0xFFE9EEF1),
    muted: Color(0xFFA7B2B9),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF2A3136),
    tint: Color(0xFF3A3843),
    successBg: Color(0xFF2D413C),
    warningBg: Color(0xFF413B2F),
    dangerBg: Color(0xFF3F3335),
    infoBg: Color(0xFF303948),
    hero: Color(0xFF0B0F12),
    onHero: Color(0xFFE9EEF1),
  ),
  'stone': ThemeTokens(
    brightness: Brightness.dark,
    primary: Color(0xFFA9C6DE),
    onPrimary: Color(0xFF0A0E11),
    surface: Color(0xFF181D21),
    background: Color(0xFF0A0E11),
    text: Color(0xFFE9EEF1),
    muted: Color(0xFFA7B2B9),
    success: Color(0xFF7FD0A8),
    warning: Color(0xFFE5B568),
    danger: Color(0xFFF2998F),
    onDanger: Color(0xFF0A0E11),
    info: Color(0xFF9DBBF7),
    border: Color(0xFF2A3136),
    tint: Color(0xFF323B43),
    successBg: Color(0xFF2D413C),
    warningBg: Color(0xFF413B2F),
    dangerBg: Color(0xFF3F3335),
    infoBg: Color(0xFF303948),
    hero: Color(0xFF0B0F12),
    onHero: Color(0xFFE9EEF1),
  ),
};

/// One name per theme id, so the picker and the settings row never change.
const Map<String, ({String nameAr, String nameEn})> _themeNames =
    <String, ({String nameAr, String nameEn})>{
  'green': (nameAr: 'أخضر طازج', nameEn: 'Fresh Green'),
  'mocha': (nameAr: 'موكا دافئة', nameEn: 'Warm Mocha'),
  'olive': (nameAr: 'زيتون هادئ', nameEn: 'Calm Olive'),
  'aubergine': (nameAr: 'ليل أرجواني', nameEn: 'Aubergine Night'),
  'stone': (nameAr: 'حجر بارد', nameEn: 'Cool Stone'),
};
/// The four themes the app ships, in the order the picker shows them.
///
/// Mocha is the owner's choice for the default (`defaultId`). Everything reads
/// through [tokensFor] so a screen never names a theme directly.
class ThemeRegistry {
  const ThemeRegistry._();

  static const String defaultId = 'green';

  /// The neutral direction the owner chose: warm paper.
  ///
  /// Pinned rather than inferred — a direction that resolved itself from a
  /// stored row, a device preference or a brightness would be one more thing
  /// that can disagree with what was signed off. Changing it is this one line.
  static const NeutralFamily defaultFamily = NeutralFamily.warm;

  /// The neutral direction in use. Switching it repaints every surface; the
  /// four theme ids stay the same, because they name accents, not palettes.
  static NeutralFamily family = defaultFamily;

  static Map<String, ThemeTokens> get _lightMap =>
      family == NeutralFamily.cool ? _coolLight : _warmLight;

  static Map<String, ThemeTokens> get _darkMap =>
      family == NeutralFamily.cool ? _coolDark : _warmDark;

  static ThemeSpec _spec(String id) => ThemeSpec(
        id: id,
        nameAr: _themeNames[id]!.nameAr,
        nameEn: _themeNames[id]!.nameEn,
        light: _lightMap[id]!,
        dark: _darkMap[id]!,
      );

  static ThemeSpec get green => _spec('green');
  static ThemeSpec get mocha => _spec('mocha');
  static ThemeSpec get olive => _spec('olive');
  static ThemeSpec get aubergine => _spec('aubergine');
  static ThemeSpec get stone => _spec('stone');

  /// The four themes the app ships, in the order the picker shows them.
  static List<ThemeSpec> get all =>
      <ThemeSpec>[green, mocha, olive, aubergine, stone];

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
