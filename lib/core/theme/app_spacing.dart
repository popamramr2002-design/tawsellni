import 'package:flutter/widgets.dart';

export 'app_radius.dart';
export 'app_shadows.dart';

/// Spacing scale: 2 / 4 / 6 / 8 / 10 / 12 / 16 / 20 / 24 / 32 / 48.
///
/// The short names (`xs`, `md`, …) are the original API and stay valid; the
/// `s<n>` names spell the pixel value so new code reads unambiguously.
class AppSpacing {
  const AppSpacing._();

  static const double s2 = 2;
  static const double s4 = 4;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s10 = 10;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s48 = 48;

  // ---- Legacy aliases (unchanged values, so existing layouts do not shift). ----
  static const double xxs = s4;
  static const double xs = s8;
  static const double sm = s12;
  static const double md = s16;
  static const double lg = s24;
  static const double xl = s32;

  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: s16, vertical: s12);
  static const EdgeInsets card = EdgeInsets.all(s16);
  static const EdgeInsets sheet = EdgeInsets.fromLTRB(s16, s8, s16, s24);

  /// Symmetric page padding for scrolling content with a 20px gutter.
  static const EdgeInsets pageWide = EdgeInsets.symmetric(horizontal: s20, vertical: s16);

  static const SizedBox h2 = SizedBox(height: s2);
  static const SizedBox h4 = SizedBox(height: s4);
  static const SizedBox h6 = SizedBox(height: s6);
  static const SizedBox h8 = SizedBox(height: s8);
  static const SizedBox h10 = SizedBox(height: s10);
  static const SizedBox h12 = SizedBox(height: s12);
  static const SizedBox h16 = SizedBox(height: s16);
  static const SizedBox h20 = SizedBox(height: s20);
  static const SizedBox h24 = SizedBox(height: s24);
  static const SizedBox h32 = SizedBox(height: s32);
  static const SizedBox h48 = SizedBox(height: s48);

  static const SizedBox w4 = SizedBox(width: s4);
  static const SizedBox w8 = SizedBox(width: s8);
  static const SizedBox w12 = SizedBox(width: s12);
  static const SizedBox w16 = SizedBox(width: s16);
  static const SizedBox w20 = SizedBox(width: s20);
  static const SizedBox w24 = SizedBox(width: s24);
}
