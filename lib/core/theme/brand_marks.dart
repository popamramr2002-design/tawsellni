import 'package:material_ui/material_ui.dart';

/// Colours that belong to someone else's brand, or to a drawing rather than to
/// this app's own palette.
///
/// They live here, in the theme layer, for two reasons. Item 2 of the design
/// list is that no screen holds a raw colour: a widget that needs one of these
/// reads it from a file, and this is the file. And they are not in the admin
/// panel because the panel holds the business's own choices — the colour
/// Vodafone's mark is drawn in is not a decision the owner of this app gets to
/// make, and a panel field nobody should ever change is worse than a named
/// constant.
///
/// A colour that *is* the business's choice, such as the accent the admin gave a
/// service, does not belong here: that one is read from the row the panel
/// writes, through [serviceAccentOf].
abstract final class BrandMarks {
  /// The marks of the cash wallets a top-up can go through.
  static const Color vodafone = Color(0xFFE60000);
  static const Color etisalat = Color(0xFF009640);
  static const Color instaPay = Color(0xFF6C2BD9);

  /// The school-trip accent on the captain's board.
  static const Color schoolTrip = Color(0xFF6C2BD9);

  /// The two tints a product card cycles through when it has no photograph.
  static const Color photoLilac = Color(0xFF8E7DF7);
  static const Color photoApricot = Color(0xFFF0764B);

  /// True black, for the QR. It must stay black on white to scan, so it does
  /// not follow the text colour the panel controls.
  static const Color qrInk = Color(0xFF000000);
}
