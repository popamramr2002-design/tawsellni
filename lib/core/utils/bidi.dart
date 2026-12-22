/// Direction control for values that must keep their own order inside an
/// Arabic paragraph.
///
/// Western digits are strong left-to-right runs, but the spaces, commas and
/// dots between their groups are neutral: an RTL paragraph lays the groups out
/// right to left, so `0114 841 4661` renders as `4661 841 0114` and
/// `30.01310, 31.20890` swaps the two numbers.
///
/// Wrapping the value in a left-to-right isolate (U+2066 … U+2069) keeps its
/// internal order and stops it from influencing the text around it. The
/// characters are invisible, so a value copied out of the screen stays clean.
///
/// [ltrIsolate] only wraps a value made of digits and separators. Arabic copy
/// is returned untouched: isolating a sentence would change how its own words
/// are laid out.
library;

final RegExp _numericValue = RegExp(r'^[\s0-9+\-.,:/()#]+$');

String ltrIsolate(String text) {
  final String trimmed = text.trim();
  if (trimmed.isEmpty || !_numericValue.hasMatch(trimmed)) return text;
  return '\u2066$text\u2069';
}
