import 'package:material_ui/material_ui.dart';

/// Typography scale for the whole app.
///
/// Tajawal is bundled in `assets/fonts` (400 / 500 / 700 / 800 / 900) so the
/// app never downloads a font at runtime and works fully offline.
class AppTextStyles {
  const AppTextStyles._();

  static const String fontFamily = 'Tajawal';

  /// Weights shipped with the app; useful for the admin font preview.
  static const List<FontWeight> weights = <FontWeight>[
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w700,
    FontWeight.w800,
    FontWeight.w900,
  ];

  static TextStyle _base({
    required double size,
    required FontWeight weight,
    double height = 1.4,
    Color? color,
    double letterSpacing = 0,
  }) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: color,
        letterSpacing: letterSpacing,
      );

  /// 32 / 800 — hero numbers, splash headlines.
  static TextStyle display32([Color? color]) =>
      _base(size: 32, weight: FontWeight.w800, height: 1.2, color: color, letterSpacing: -0.4);

  /// 24 / 800 — screen titles.
  static TextStyle h1([Color? color]) =>
      _base(size: 24, weight: FontWeight.w800, height: 1.25, color: color, letterSpacing: -0.2);

  /// 20 / 700 — section titles.
  static TextStyle h2([Color? color]) => _base(size: 20, weight: FontWeight.w700, height: 1.3, color: color);

  /// 16 / 700 — card titles.
  static TextStyle h3([Color? color]) => _base(size: 16, weight: FontWeight.w700, height: 1.35, color: color);

  /// 14 / 700 — list titles, labels.
  static TextStyle h4([Color? color]) => _base(size: 14, weight: FontWeight.w700, height: 1.35, color: color);

  /// 13 / 400 — body copy.
  static TextStyle body13([Color? color]) =>
      _base(size: 13, weight: FontWeight.w400, height: 1.55, color: color);

  /// 11 / 500 — captions, helper text.
  static TextStyle caption11([Color? color]) =>
      _base(size: 11, weight: FontWeight.w500, height: 1.45, color: color);

  /// 9 / 500 — badges and micro labels.
  static TextStyle micro9([Color? color]) =>
      _base(size: 9, weight: FontWeight.w500, height: 1.3, color: color, letterSpacing: 0.3);

  /// Maps the scale onto Material's [TextTheme] slots.
  static TextTheme textTheme(Color primary, Color secondary) => TextTheme(
        displayLarge: display32(primary),
        displayMedium: _base(size: 28, weight: FontWeight.w800, height: 1.2, color: primary),
        displaySmall: display32(primary),
        headlineLarge: _base(size: 26, weight: FontWeight.w800, height: 1.25, color: primary),
        headlineMedium: h1(primary),
        headlineSmall: h2(primary),
        titleLarge: _base(size: 18, weight: FontWeight.w700, color: primary),
        titleMedium: h3(primary),
        titleSmall: h4(primary),
        bodyLarge: _base(size: 15, weight: FontWeight.w400, height: 1.5, color: primary),
        bodyMedium: body13(primary),
        bodySmall: caption11(secondary),
        labelLarge: _base(size: 15, weight: FontWeight.w700, color: primary),
        labelMedium: _base(size: 13, weight: FontWeight.w600, color: primary),
        labelSmall: caption11(secondary),
      );
}
