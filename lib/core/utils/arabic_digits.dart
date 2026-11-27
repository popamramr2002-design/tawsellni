/// Arabic-Indic digit helpers (٠١٢٣٤٥٦٧٨٩).
///
/// `intl` already renders `ar_EG` numbers with Arabic-Indic digits, but the app
/// also receives raw strings from forms, Supabase and deep links. This utility
/// normalises both directions and can be switched off (some users prefer the
/// western digits for phone numbers and prices).
class ArabicDigits {
  const ArabicDigits._();

  static const List<String> western = <String>['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  static const List<String> arabic = <String>['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

  static bool _enabled = true;

  /// Whether [format] converts digits. Defaults to true (Arabic UI).
  static bool get enabled => _enabled;

  static void setEnabled(bool value) => _enabled = value;

  /// 1234 → ١٢٣٤
  static String toArabic(String input) {
    final StringBuffer buffer = StringBuffer();
    for (final int rune in input.runes) {
      final int index = rune >= 0x30 && rune <= 0x39 ? rune - 0x30 : -1;
      buffer.write(index >= 0 ? arabic[index] : String.fromCharCode(rune));
    }
    return buffer.toString();
  }

  /// ١٢٣٤ → 1234
  static String toWestern(String input) {
    final StringBuffer buffer = StringBuffer();
    for (final int rune in input.runes) {
      final int index = rune >= 0x0660 && rune <= 0x0669 ? rune - 0x0660 : -1;
      buffer.write(index >= 0 ? western[index] : String.fromCharCode(rune));
    }
    return buffer.toString();
  }

  /// Converts the digits of [value] when Arabic digits are enabled.
  ///
  /// [grouping] inserts thousands separators (`12,500` → `١٢٬٥٠٠`). On by
  /// default: prices and counts read better grouped, and the separator follows
  /// the digit set (Arabic U+066C `٬`, western `,`).
  static String format(num value, {bool? useArabic, bool grouping = true}) {
    final bool arabicOn = useArabic ?? _enabled;
    String text = value is int || value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();

    if (grouping) {
      final bool negative = text.startsWith('-');
      if (negative) text = text.substring(1);
      final List<String> parts = text.split('.');
      final String whole = parts.first;
      final String separator = arabicOn ? '\u066C' : ',';
      final StringBuffer grouped = StringBuffer();
      for (int i = 0; i < whole.length; i++) {
        if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(separator);
        grouped.write(whole[i]);
      }
      text = '${negative ? '-' : ''}$grouped${parts.length > 1 ? '.${parts[1]}' : ''}';
    }

    return arabicOn ? toArabic(text) : text;
  }

  /// Normalises user input before validation or storage (keeps `+`, `@`, `.`).
  static String normaliseInput(String input) => toWestern(input).trim();

  /// ٠١٠١٢٣٤٥٦٧٨ → 01012345678
  static String normalisePhone(String input) =>
      toWestern(input).replaceAll(RegExp(r'[^0-9+]'), '');

  /// Masks all but the last [visible] digits: •••• ٥٦٧٨
  static String mask(String input, {int visible = 4, String maskChar = '•'}) {
    final String westernValue = toWestern(input);
    if (westernValue.length <= visible) return _enabled ? toArabic(input) : input;
    final String tail = westernValue.substring(westernValue.length - visible);
    final String masked = maskChar * (westernValue.length - visible) + tail;
    return _enabled ? toArabic(masked) : masked;
  }
}
