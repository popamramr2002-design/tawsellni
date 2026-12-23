import 'package:flutter/widgets.dart';

/// Elevation tokens. Shadows are tinted with the brand navy instead of pure
/// black, so cards feel part of the surface rather than dirty.
class AppShadow {
  const AppShadow._();

  /// Near-black with a green cast, not the old navy: on a white page a navy
  /// shadow reads as a cold smudge, and this app is food.
  static const Color _tint = Color(0xFF0E1A14);

  // Softer and wider than the old scale, and never tight: a card on a white
  // page has to look lifted, not outlined. Each step roughly doubles the reach
  // so a sheet, a card and a floating button read as three distances.
  static const List<BoxShadow> sm = <BoxShadow>[
    BoxShadow(color: Color(0x0A0E1A14), blurRadius: 18, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x080E1A14), blurRadius: 4, offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> md = <BoxShadow>[
    BoxShadow(color: Color(0x120E1A14), blurRadius: 28, offset: Offset(0, 10)),
    BoxShadow(color: Color(0x0A0E1A14), blurRadius: 6, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> lg = <BoxShadow>[
    BoxShadow(color: Color(0x180E1A14), blurRadius: 40, offset: Offset(0, 16)),
    BoxShadow(color: Color(0x0C0E1A14), blurRadius: 8, offset: Offset(0, 3)),
  ];

  static const List<BoxShadow> xl = <BoxShadow>[
    BoxShadow(color: Color(0x1F0E1A14), blurRadius: 56, offset: Offset(0, 24)),
    BoxShadow(color: Color(0x100E1A14), blurRadius: 12, offset: Offset(0, 4)),
  ];

  /// Shadow of a panel that sits on top of the content (floating CTA, sheet).
  static const List<BoxShadow> overlay = <BoxShadow>[
    BoxShadow(color: Color(0x260E1A14), blurRadius: 48, offset: Offset(0, 18)),
  ];

  // ---- Legacy names kept so existing screens keep compiling unchanged. ----
  static const List<BoxShadow> card = sm;
  static const List<BoxShadow> floating = md;
  static const List<BoxShadow> bottomBar = <BoxShadow>[
    BoxShadow(color: Color(0x141B3A5C), blurRadius: 20, offset: Offset(0, -6)),
  ];

  /// Convenience: the same shadow painted with a caller-provided tint.
  static List<BoxShadow> tinted(Color color, {double blurRadius = 18, double y = 8}) =>
      <BoxShadow>[
        BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: blurRadius, offset: Offset(0, y)),
      ];

  /// Exposed for documentation/tests: the navy used to tint every shadow.
  static Color get tint => _tint;
}
