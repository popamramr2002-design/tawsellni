import 'package:material_ui/material_ui.dart';

/// One selectable brand font.
@immutable
class AppFontOption {
  const AppFontOption(this.family, this.label, {this.bundled = true});

  final String family;
  final String label;

  /// False for families the admin dashboard offers but this build does not
  /// ship; selecting one falls back to [AppFonts.defaultFamily] instead of
  /// rendering a system font silently.
  final bool bundled;
}

/// The font choices exposed by the dashboard (`app_settings.font_family`).
///
/// Only the bundled families change the screen; [resolve] maps anything else to
/// the default so a typo in the admin row can never degrade typography.
class AppFonts {
  const AppFonts._();

  static const String defaultFamily = 'Tajawal';

  static const List<AppFontOption> available = <AppFontOption>[
    AppFontOption('Tajawal', 'Tajawal — الافتراضي'),
    // The Cairo TTFs that used to ship here were not valid font files, so the
    // family never loaded and every style that asked for it painted tofu.
    // The name stays in the list so an admin row that still says Cairo keeps
    // working; [resolve] maps it to the bundled face instead.
    AppFontOption('Cairo', 'Cairo — عريض', bundled: false),
    // Not in pubspec/assets yet: offered so the dashboard can record the
    // intent, resolved to Tajawal until the files are added.
    AppFontOption('Almarai', 'Almarai (قريبًا)', bundled: false),
  ];

  static List<String> get families =>
      available.map((AppFontOption font) => font.family).toList(growable: false);

  static AppFontOption optionFor(String? family) {
    for (final AppFontOption option in available) {
      if (option.family.toLowerCase() == (family ?? '').toLowerCase()) return option;
    }
    return available.first;
  }

  /// A family name Flutter can actually render.
  static String resolve(String? family) {
    final AppFontOption option = optionFor(family);
    return option.bundled ? option.family : defaultFamily;
  }

  static bool isBundled(String? family) => optionFor(family).bundled;
}
