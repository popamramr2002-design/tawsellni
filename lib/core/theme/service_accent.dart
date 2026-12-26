import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// The accent colour the admin gave a service, as a screen paints it.
///
/// `services.color_theme` is the one place that fact lives: the home row, the
/// service's own screens and the panel's colour picker all read it. A screen
/// that writes the same hex as a constant is the same fact in a second place,
/// and the day the owner changes the colour in the panel that screen keeps the
/// old one — the defect the design list keeps naming.
///
/// A row with no colour, or one that does not parse, falls back to the brand's
/// primary rather than to a colour of its own, so a missing value never paints
/// a colour nobody chose.
Color serviceAccentOf(String colorTheme, {Color? fallback}) {
  final Color base = fallback ?? AppColors.primary;
  final String cleaned = colorTheme.trim().replaceFirst('#', '');
  if (cleaned.length != 6) return base;
  final int? value = int.tryParse(cleaned, radix: 16);
  if (value == null) return base;
  return Color.fromARGB(
    255,
    (value >> 16) & 0xFF,
    (value >> 8) & 0xFF,
    value & 0xFF,
  );
}

/// [color] darkened toward black, for a gradient's far stop or a pressed state.
Color shadeOf(Color color, double amount) =>
    Color.lerp(color, Colors.black, amount) ?? color;

/// [color] lifted toward white, for a tint or a soft background.
Color tintOf(Color color, double amount) =>
    Color.lerp(color, Colors.white, amount) ?? color;
