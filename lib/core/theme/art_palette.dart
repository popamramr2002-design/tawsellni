import 'package:material_ui/material_ui.dart';

/// The colours the built-in service artwork is drawn with.
///
/// These are illustration colours, not brand values: the body of a drawn
/// motorbike, the ink of a shadow, the three dots on a parcel. They live here,
/// named, for one reason — a screen may not carry a colour literal, because a
/// literal on a screen is a value the design system cannot change in one place.
///
/// They are deliberately **not** read from `services.color_theme`. That column is
/// the accent a service's tile carries, and every row in production has one; but
/// tinting a drawn vehicle with its service's accent would flatten thirteen
/// illustrations into one colour. Two different facts, two different homes.
class ArtPalette {
  const ArtPalette._();

  /// The two-stop gradient behind each kind of artwork, keyed by the enum's name
  /// so a new kind without a gradient falls back rather than crashing.
  static const Map<String, List<Color>> gradients = <String, List<Color>>{
    'city': <Color>[Color(0xFF3CBDF2), Color(0xFF0C77AD)],
    'intercity': <Color>[Color(0xFF6A8BFF), Color(0xFF2E47AE)],
    'freight': <Color>[Color(0xFF5A90B6), Color(0xFF1C4A69)],
    'market': <Color>[Color(0xFF46D8A8), Color(0xFF0F7E63)],
    'motorbike': <Color>[Color(0xFF3ACBD0), Color(0xFF0B7A90)],
    'car': <Color>[Color(0xFF57AEF7), Color(0xFF125A9E)],
    'premiumCar': <Color>[Color(0xFF9C8BFA), Color(0xFF4630B4)],
    'van': <Color>[Color(0xFF6C98F7), Color(0xFF2A4DA3)],
    'pickup': <Color>[Color(0xFF74A6C2), Color(0xFF2B5A76)],
    'parcel': <Color>[Color(0xFFF7B141), Color(0xFFB0680A)],
    'rickshaw': <Color>[Color(0xFF51CC73), Color(0xFF116B39)],
    'lightTruck': <Color>[Color(0xFF6B8CA3), Color(0xFF27434F)],
    'truck': <Color>[Color(0xFF7A8B99), Color(0xFF1E3038)],
  };

  /// The ink every illustration is shaded with, always at a low alpha.
  static const Color ink = Color(0xFF0C2536);

  /// The three dots that stand for a parcel's contents.
  static const Color dotAmber = Color(0xFFFFCB57);
  static const Color dotLime = Color(0xFFD8F7C9);
  static const Color dotCoral = Color(0xFFFF9E6B);

  static List<Color> gradientFor(String kind) =>
      gradients[kind] ?? gradients['city']!;
}
