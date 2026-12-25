import 'package:flutter/widgets.dart';

/// Corner radii scale used everywhere: 8 / 12 / 16 / 20 / 24 / full.
///
/// Screens reach these through `app_spacing.dart`, which re-exports this file,
/// so every existing `AppRadius.mdAll` call keeps working with the new scale.
class AppRadius {
  const AppRadius._();

  /// The smallest corner the system names: chips and inline pills.
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double pill = 999;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius xxlAll = BorderRadius.all(Radius.circular(xxl));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));

  /// Top-only rounding for bottom sheets and sticky panels.
  static const BorderRadius sheetTop = BorderRadius.vertical(top: Radius.circular(xxl));
}
