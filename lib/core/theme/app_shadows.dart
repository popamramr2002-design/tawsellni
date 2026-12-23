import 'package:flutter/widgets.dart';

/// Elevation tokens. Shadows are tinted with the brand navy instead of pure
/// black, so cards feel part of the surface rather than dirty.
class AppShadow {
  const AppShadow._();

  /// Brand navy at very low opacity.
  static const Color _tint = Color(0xFF1B3A5C);

  static const List<BoxShadow> sm = <BoxShadow>[
    BoxShadow(color: Color(0x0D1B3A5C), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> md = <BoxShadow>[
    BoxShadow(color: Color(0x141B3A5C), blurRadius: 16, offset: Offset(0, 6)),
  ];

  static const List<BoxShadow> lg = <BoxShadow>[
    BoxShadow(color: Color(0x1A1B3A5C), blurRadius: 24, offset: Offset(0, 10)),
  ];

  static const List<BoxShadow> xl = <BoxShadow>[
    BoxShadow(color: Color(0x241B3A5C), blurRadius: 36, offset: Offset(0, 16)),
  ];

  /// Shadow of a panel that sits on top of the content (floating CTA, sheet).
  static const List<BoxShadow> overlay = <BoxShadow>[
    BoxShadow(color: Color(0x291B3A5C), blurRadius: 32, offset: Offset(0, 12)),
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
