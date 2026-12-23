/// Direction helpers for text that mixes Arabic words with a run of Latin
/// digits and neutral marks.
///
/// A paragraph in Arabic lays its runs right to left. The slash between two
/// numbers is neutral, so the pair `0 / 11` in an Arabic paragraph paints as
/// `11 / 0`: each number keeps its own direction and the two swap places. The
/// login counter showed exactly that, and it is wrong in a way nobody notices
/// until the two numbers differ.
///
/// Wrapping the pair in an isolate keeps its own order and leaves the words
/// around it alone, which a `Directionality` widget cannot do: that flips the
/// Arabic word too.
abstract final class Bidi {
  const Bidi._();

  /// `U+2066` LEFT-TO-RIGHT ISOLATE … `U+2069` POP DIRECTIONAL ISOLATE.
  ///
  /// Both characters are part of the bidi algorithm and paint nothing, so this
  /// changes the order on screen and nothing else.
  static String ltr(String text) => '\u2066$text\u2069';
}
