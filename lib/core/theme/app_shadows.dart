import 'package:flutter/widgets.dart';

import 'app_colors.dart';

/// Elevation tokens, tinted with the active palette instead of pure black, so a
/// card feels part of the surface rather than dirty.
///
/// The tint used to be a fixed navy, from before the app was green: every shadow
/// in the app was the old product's colour. It is the palette's deep brand tone
/// now, which means these cannot be `const` - and neither can a widget that
/// holds them, which is why [AppCard] takes a nullable shadow and resolves it in
/// build.
class AppShadow {
  const AppShadow._();

  /// The palette's deep brand tone, at very low opacity.
  static Color get _tint => AppColors.primaryDeep;

  static List<BoxShadow> get sm => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
      ];

  static List<BoxShadow> get md => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.08), blurRadius: 16, offset: const Offset(0, 6)),
      ];

  static List<BoxShadow> get lg => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 10)),
      ];

  static List<BoxShadow> get xl => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.14), blurRadius: 36, offset: const Offset(0, 16)),
      ];

  /// Shadow of a panel that sits on top of the content (floating CTA, sheet).
  static List<BoxShadow> get overlay => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.16), blurRadius: 32, offset: const Offset(0, 12)),
      ];

  // ---- Legacy names kept so existing screens keep compiling unchanged. ----
  static List<BoxShadow> get card => sm;
  static List<BoxShadow> get floating => md;
  static List<BoxShadow> get bottomBar => <BoxShadow>[
        BoxShadow(color: _tint.withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, -6)),
      ];

  /// Convenience: the same shadow painted with a caller-provided tint.
  static List<BoxShadow> tinted(Color color, {double blurRadius = 18, double y = 8}) =>
      <BoxShadow>[
        BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: blurRadius, offset: Offset(0, y)),
      ];

  /// Exposed for documentation/tests: the navy used to tint every shadow.
  static Color get tint => _tint;
}
