import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_colors.dart';
import 'fonts.dart';
import 'theme_settings.dart';

/// The admin-tunable half of the typography: which bundled family and how big.
@immutable
class ThemePreferences {
  const ThemePreferences({
    this.fontFamily = AppFonts.defaultFamily,
    this.fontScale = 1,
  });

  final String fontFamily;
  final double fontScale;

  /// Clamped so a dashboard value cannot break a layout (85% … 135%).
  double get safeScale => fontScale.clamp(ThemeSettings.minFontScale, ThemeSettings.maxFontScale);

  bool get isDefault =>
      fontFamily == AppFonts.defaultFamily && (safeScale - 1).abs() < 0.001;

  ThemePreferences copyWith({String? fontFamily, double? fontScale}) => ThemePreferences(
        fontFamily: fontFamily ?? this.fontFamily,
        fontScale: fontScale ?? this.fontScale,
      );

  @override
  bool operator ==(Object other) =>
      other is ThemePreferences &&
      other.fontFamily == fontFamily &&
      (other.fontScale - fontScale).abs() < 0.0001;

  @override
  int get hashCode => Object.hash(fontFamily, fontScale);

  @override
  String toString() => 'ThemePreferences($fontFamily ×$fontScale)';
}

/// Holds the active typography and applies it to the app.
///
/// `main.dart` watches this provider and passes the values to `AppTheme`, so a
/// change repaints the whole app without touching a screen. The colours stay in
/// [AppColors]; the tier colours have their own [TierColorSettings].
class ThemeController extends Notifier<ThemePreferences> {
  @override
  ThemePreferences build() => ThemePreferences(
        fontFamily: AppFonts.resolve(ThemeSettings.fontFamily),
        fontScale: (ThemeSettings.fontScale ?? 1)
            .clamp(ThemeSettings.minFontScale, ThemeSettings.maxFontScale),
      );

  /// Only bundled families reach the theme (`Almarai` resolves to Tajawal).
  void setFontFamily(String family) {
    state = state.copyWith(fontFamily: AppFonts.resolve(family));
  }

  void setFontScale(double scale) {
    state = state.copyWith(
      fontScale: scale.clamp(ThemeSettings.minFontScale, ThemeSettings.maxFontScale),
    );
  }

  /// Back to the brand defaults (Tajawal at 100%).
  void reset() => state = const ThemePreferences();
}

final NotifierProvider<ThemeController, ThemePreferences> themePreferencesProvider =
    NotifierProvider<ThemeController, ThemePreferences>(ThemeController.new);

/// Repaints when the palette changes; kept next to the controller so screens
/// that need the raw colours have one import.
AppPalette get activePalette => AppColors.palette;
