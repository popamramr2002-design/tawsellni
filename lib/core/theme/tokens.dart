/// The design system, behind one import.
///
/// Every value a screen is allowed to paint comes from here: spacing, type,
/// radii, elevation, colour, control sizes and the grid. The classes already
/// existed and are re-exported rather than copied — a second system beside
/// `ThemeTokens` would be the worst of both worlds, and the palette is data
/// (four themes, contrast-tested) that this file must not duplicate.
///
/// The rule this file exists for: **a screen writes a name, not a number.**
/// `test/design_guard_test.dart` fails the build when a raw number, colour or
/// size appears in `lib/features/**/presentation/**`, and its baseline only ever
/// shrinks. Tonight's two defects were both a number typed by hand — 214 in a
/// grid delegate, and a danger colour on a form nobody had touched.
library;

import 'package:material_ui/material_ui.dart';

import 'app_spacing.dart';

export 'app_colors.dart';
export 'app_radius.dart';
export 'app_shadows.dart';
export 'app_spacing.dart';
export 'app_text_styles.dart';

/// Sizes for things a person touches.
///
/// These were magic numbers in a dozen files: an add button 26 wide here, 32
/// there; an icon 16, 18 or 20 depending on who wrote the screen.
abstract final class AppControl {
  const AppControl._();

  /// The smallest target a finger is expected to hit on purpose.
  static const double tapTarget = 48;

  /// The add button on a product card, and its icon.
  static const double addButton = 26;
  static const double addIcon = 16;

  /// The default inline icon: a row's leading glyph, a field's suffix.
  static const double icon = 20;

  /// The glyph inside a chip.
  static const double chipIcon = 16;

  /// A card's picture. A shelf image is an aid to recognition, not the product.
  static const double cardImage = 108;

  /// The height of a single-line text field.
  static const double field = 52;

  /// The account avatar in the drawer header: a circle, so its radius and the
  /// glyph inside it are the same number. It was 26 typed twice in one widget.
  static const double avatar = 26;
}

/// The grid a catalogue is laid out on.
///
/// `shelfExtent` is here because its absence caused the defect that started this
/// work: 214 was typed into a `SliverGridDelegate`, two cards filled the screen,
/// and nothing said what the number meant. It is named here so it exists once.
abstract final class AppGrid {
  const AppGrid._();

  /// Three across at 390 — a shelf of nine visible at once.
  static const int shelfColumns = 3;

  /// The height of one shelf card at [shelfColumns].
  static const double shelfExtent = 196;

  /// The gap between cards.
  static const double gap = AppSpacing.s8;

  /// A screen's own page padding, for the surfaces that are not a list.
  static const EdgeInsets page = EdgeInsets.all(AppSpacing.md);
}
