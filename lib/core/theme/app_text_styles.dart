import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'fonts.dart';

/// Typography scale for the whole app.
///
/// Tajawal is bundled in `assets/fonts` (400 / 500 / 700 / 800 / 900) so the
/// app never downloads a font at runtime and works fully offline.
///
/// ## The scale
///
/// Four steps and a floor, not eight near-identical values:
///
/// | step | size | weight | colour role |
/// |------|------|--------|-------------|
/// | 24   | 24   | 700    | title       |
/// | 20   | 20   | 700    | title       |
/// | 16   | 16   | 700    | title       |
/// | 13   | 13   | 500    | body        |
/// | 12   | 12   | 400    | note        |
///
/// **Nothing renders below 12.** The app used to set captions at 11 and badges
/// at 9, and at 11 the dot on a «خ» disappears: «المطبخ» reads as «المطبع» in a
/// 390-wide capture, which is how the owner read it and how it came back to us.
/// 12 is the floor for Arabic at phone size, and `test/typography_gate_test.dart`
/// fails the build on anything smaller.
///
/// ## The colours
///
/// A style carries its colour role by default, so a screen that says
/// `body13()` gets body text and one that says `h3()` gets a title, without
/// anyone passing `AppColors.textPrimary` and flattening the hierarchy back to
/// one colour. Passing a colour explicitly still wins, for the places where the
/// text sits on a tinted surface and the role colour would be wrong.
class AppTextStyles {
  const AppTextStyles._();

  static const String fontFamily = AppFonts.defaultFamily;

  /// Weights shipped with the app; useful for the admin font preview.
  static const List<FontWeight> weights = <FontWeight>[
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w700,
    FontWeight.w800,
    FontWeight.w900,
  ];

  // ---- the scale, in one place ----
  static const double sizeDisplay = 24;
  static const double sizeH1 = 24;
  static const double sizeH2 = 20;
  static const double sizeH3 = 16;
  static const double sizeH4 = 13;
  static const double sizeBody = 13;
  static const double sizeLabel = 14;
  static const double sizeCaption = 12;

  /// The smallest size the app is allowed to paint. Arabic below this loses its
  /// dots at phone size; see the note on the class.
  static const double minSize = 12;

  // ---- the weights, in one place ----
  static const FontWeight titleWeight = FontWeight.w700;
  static const FontWeight bodyWeight = FontWeight.w500;
  static const FontWeight noteWeight = FontWeight.w400;

  /// Between body and title: a label that has to name something at body size
  /// without turning into a heading.
  static const FontWeight labelWeight = FontWeight.w600;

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

  /// 24 / 700 — hero numbers, splash headlines.
  static TextStyle display32([Color? color]) => _base(
        size: sizeDisplay,
        weight: titleWeight,
        height: 1.2,
        color: color ?? AppColors.textTitle,
        letterSpacing: -0.4,
      );

  /// 24 / 700 — screen titles.
  static TextStyle h1([Color? color]) => _base(
        size: sizeH1,
        weight: titleWeight,
        height: 1.25,
        color: color ?? AppColors.textTitle,
        letterSpacing: -0.2,
      );

  /// 20 / 700 — section titles.
  static TextStyle h2([Color? color]) => _base(
        size: sizeH2,
        weight: titleWeight,
        height: 1.3,
        color: color ?? AppColors.textTitle,
      );

  /// 16 / 700 — card titles.
  static TextStyle h3([Color? color]) => _base(
        size: sizeH3,
        weight: titleWeight,
        height: 1.35,
        color: color ?? AppColors.textTitle,
      );

  /// The letter on a tile that stands in for a missing photo.
  ///
  /// The size is the tile's, not the type scale's: the letter has to fill a box
  /// whose height the caller knows and the scale does not, and a monogram that
  /// followed the scale would be a small letter floating in a big square. The
  /// weight and the family are still the app's — [titleWeight], bundled face —
  /// so the tile reads as part of the design and not as a fallback glyph.
  static TextStyle monogram(double size, [Color? color]) => _base(
        size: size,
        weight: titleWeight,
        height: 1,
        color: color ?? AppColors.primary,
      );

  /// 13 / 700 — list titles and labels that sit inside body-sized rows.
  static TextStyle h4([Color? color]) => _base(
        size: sizeH4,
        weight: titleWeight,
        height: 1.35,
        color: color ?? AppColors.textTitle,
      );

  /// 13 / 500 — body copy.
  static TextStyle body13([Color? color]) => _base(
        size: sizeBody,
        weight: bodyWeight,
        height: 1.55,
        color: color ?? AppColors.textBody,
      );

  /// 12 / 400 — captions, helper text, chips.
  ///
  /// The name is history: it was 11 when the app was written, and the size is
  /// now the floor. Renaming it would touch two hundred call sites for nothing.
  static TextStyle caption11([Color? color]) => _base(
        size: sizeCaption,
        weight: noteWeight,
        height: 1.45,
        color: color ?? AppColors.textSecondary,
      );

  /// 13 / 600 — a label that names the field under it.
  ///
  /// At 500 it was the same weight as the text inside the field and read as
  /// decoration; at 700 it competed with the section heading above it.
  static TextStyle body13Strong([Color? color]) => _base(
        size: sizeBody,
        weight: labelWeight,
        height: 1.35,
        color: color ?? AppColors.textTitle,
      );

  /// 14 / 500 — a menu row's name: a drawer row, a sheet row.
  ///
  /// It was the missing step. Rows were being drawn with Material's
  /// `labelLarge` plus a `fontWeight:` at the call site, which is the pattern
  /// `test/typography_gate_test.dart` exists to stop: a screen that needs a
  /// weight has no name to ask the scale for. 14 is a row's size — bigger than
  /// body at 13, well under a card title at 16 — so it belongs here.
  static TextStyle label14([Color? color]) => _base(
        size: sizeLabel,
        weight: bodyWeight,
        // 1.6, not 1.35: at 14 the Arabic ascenders and the descenders of «ي»
        // and «ر» reach past a 1.35 line box, and a `maxLines: 1` row clips
        // them flat. He saw it in the drawer: «تبديل الدور» sheared across its
        // whole width.
        height: 1.6,
        color: color ?? AppColors.textBody,
      );

  /// 14 / 600 — the same row when it is the one in force.
  ///
  /// 600 and not 700: a selected row must not outrank the sheet's own title at
  /// 16 / 700, which is the only thing above it on the screen.
  static TextStyle label14Strong([Color? color]) => _base(
        size: sizeLabel,
        weight: labelWeight,
        height: 1.6,
        color: color ?? AppColors.textTitle,
      );

  /// 12 / 400 / roomy — the second line of a two-line row.
  ///
  /// A row's subtitle sits under a 14 name and carries Arabic with descenders
  /// («كابتن» alone ends in a bowl that a 1.45 line box cuts). The extra air is
  /// the difference between a caption and a caption that looks broken, and a
  /// two-line row is the only place it is needed — which is why it is its own
  /// style instead of a taller `caption11` everywhere.
  static TextStyle caption11Row([Color? color]) => _base(
        size: sizeCaption,
        weight: noteWeight,
        height: 1.7,
        color: color ?? AppColors.textSecondary,
      );

  /// 12 / 600 / roomy — the same line, when it has to hold a heading's weight.
  static TextStyle caption11RowStrong([Color? color]) => _base(
        size: sizeCaption,
        weight: labelWeight,
        height: 1.7,
        color: color ?? AppColors.textSecondary,
      );

  /// 12 / 600 — a caption that has to hold its own on a picture or a chip.
  static TextStyle caption11Strong([Color? color]) => _base(
        size: sizeCaption,
        weight: labelWeight,
        height: 1.3,
        color: color ?? AppColors.textSecondary,
      );

  /// 12 / 700 — the count that leads a bar, where the number is the message.
  static TextStyle caption11Bold([Color? color]) => _base(
        size: sizeCaption,
        weight: titleWeight,
        height: 1.3,
        color: color ?? AppColors.textSecondary,
      );

  /// 12 / 400 — badges and micro labels: the floor, with a little air.
  static TextStyle micro9([Color? color]) => _base(
        size: sizeCaption,
        weight: bodyWeight,
        height: 1.3,
        color: color ?? AppColors.textSecondary,
        letterSpacing: 0.2,
      );

  /// 12 / 700 — a chip label at the floor size, where the word has to hold its
  /// own inside a tinted pill. The step exists so a chip never reaches for
  /// `copyWith(fontWeight:)` and quietly invents a weight the scale does not have.
  static TextStyle micro9Bold([Color? color]) => _base(
        size: sizeCaption,
        weight: titleWeight,
        height: 1.3,
        color: color ?? AppColors.textSecondary,
        letterSpacing: 0.2,
      );

  /// Maps the scale onto Material's [TextTheme] slots.
  ///
  /// The colours are passed in rather than read from [AppColors]: this runs
  /// while a `ThemeData` is being built, which can be for a brightness the app
  /// is not painting right now.
  static TextTheme textTheme({
    required Color title,
    required Color body,
    required Color note,
  }) =>
      TextTheme(
        displayLarge: display32(title),
        displayMedium: h1(title),
        displaySmall: h1(title),
        headlineLarge: h1(title),
        headlineMedium: h1(title),
        headlineSmall: h2(title),
        titleLarge: h3(title),
        titleMedium: h3(title),
        titleSmall: h4(title),
        bodyLarge: body13(body),
        bodyMedium: body13(body),
        bodySmall: caption11(note),
        labelLarge: _base(size: sizeLabel, weight: titleWeight, color: title),
        labelMedium: _base(size: sizeCaption, weight: bodyWeight, color: body),
        labelSmall: caption11(note),
      );
}
