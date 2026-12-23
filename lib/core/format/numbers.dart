import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../observability/app_logger.dart';

/// Which numeral system the whole app prints in.
///
/// 12345 (`latin`) or ١٢٣٤٥ (`arabic`). One value, one reader: every number a
/// person can see comes out of [Numbers], and the choice comes from a single
/// `app_settings` row the admin panel writes.
enum NumeralSystem {
  latin,
  arabic;

  static NumeralSystem parse(Object? raw) {
    final String text = (raw ?? '').toString().trim().toLowerCase();
    return text == 'arabic' || text == 'ar' ? NumeralSystem.arabic : NumeralSystem.latin;
  }

  String get code => this == NumeralSystem.arabic ? 'arabic' : 'latin';

  /// The `intl` locale that renders digits and separators for this system.
  ///
  /// `ar_EG` gives Arabic-Indic digits and the Arabic separators; `en_US` gives
  /// Latin digits with `.` and `,`. Nothing else in the app may pick a locale
  /// for numbers.
  String get locale => this == NumeralSystem.arabic ? 'ar_EG' : 'en_US';
}

/// The single place a number becomes text.
///
/// Before this existed the app had five parallel paths — `Money`, a manual
/// `ArabicDigits` converter with a switch nothing ever set, `AppLocalizations`,
/// raw `toStringAsFixed`, and `DateFormat('ar_EG')` — and they disagreed, so one
/// screen could print `٠ ج.م` beside `0.0 كم`. Every one of them now delegates
/// here, and the numeral system is read once from `app_settings.number_system`.
///
/// What does **not** go through here, on purpose: phone numbers, OTP codes,
/// order ids, uuids, latitude/longitude and any key that is compared or looked
/// up. Converting those breaks a lookup, and several of them are meant to be
/// copied. They keep their own Latin text.
class Numbers {
  const Numbers._();

  /// The `app_settings` row the panel writes.
  static const String rowKey = 'number_system';

  /// Latin is the owner's choice for the default. The row wins once it exists.
  static NumeralSystem _system = NumeralSystem.latin;

  static NumeralSystem get system => _system;

  static String get locale => _system.locale;

  static NumberFormat? _money;
  static NumberFormat? _whole;
  static NumberFormat? _oneDecimal;
  static NumberFormat? _twoDecimals;

  /// Arabic formatting brings two characters Tajawal cannot draw: the Arabic
  /// decimal separator U+066B, the thousands separator U+066C, and the Arabic
  /// letter mark U+061C that `intl` inserts for bidi. A missing glyph comes from
  /// a fallback font, and at 34px the decimal separator reads as the digit ١ —
  /// which is how `١٠٠٫٠٠` was read as `١٠٠١٠٠`. So Arabic-Indic digits keep the
  /// separators the bundled face actually has: `.` and `,`.
  ///
  /// `test/number_font_coverage_test.dart` asserts every character this class
  /// can emit exists in the font, so a future separator cannot slip back in.
  static String _render(NumberFormat format, num value) => format
      .format(value)
      .replaceAll('\u066B', '.')
      .replaceAll('\u066C', ',')
      .replaceAll('\u061C', '');

  static void _rebuild() {
    final String l = locale;
    _money = NumberFormat('#,##0.00', l);
    _whole = NumberFormat('#,##0', l);
    _oneDecimal = NumberFormat('#,##0.0', l);
    _twoDecimals = NumberFormat('#,##0.00', l);
  }

  /// Switches the system for every screen. Called at startup, and by the
  /// appearance preference when the admin publishes a different value.
  static void setSystem(NumeralSystem value) {
    if (value == _system && _money != null) return;
    _system = value;
    _rebuild();
  }

  /// `1,500.50 ج.م` (Latin) or `١٬٥٠٠٫٥٠ ج.م` (Arabic), never `1500.5`.
  ///
  /// [compact] drops the decimals: `1,500 ج.م`.
  static String money(num value, {
    bool withCurrency = true,
    bool compact = false,
    String? symbol,
  }) {
    if (_money == null) _rebuild();
    final String text = _render(compact ? _whole! : _money!, value);
    return withCurrency ? '$text ${symbol ?? AppConfig.currencySymbol}' : text;
  }

  /// A plain number with grouping. [decimals] fixes the fraction digits;
  /// omit it to show as many as the value needs.
  static String number(num value, {int? decimals}) {
    if (_money == null) _rebuild();
    if (decimals == null) return _render(_whole!, value);
    if (decimals <= 0) return _render(_whole!, value);
    // Fixed fraction digits: a distance of zero is `0.0 كم`, not `0 كم`, and a
    // price with two decimals keeps both. `#` drops trailing zeros and silently
    // changes what a screen says.
    if (decimals == 1) return _render(_oneDecimal!, value);
    if (decimals == 2) return _render(_twoDecimals!, value);
    return _render(NumberFormat('#,##0.${'0' * decimals}', locale), value);
  }

  /// `12.4 كم` / `١٢٫٤ كم`. The unit is the caller's: it comes from the ARB
  /// (`km`), not from here, so this file holds no user-visible text.
  static String distance(num km, {required String unit}) =>
      '${number(km, decimals: 1)} $unit';

  /// `12%` / `١٢٪`. The sign is the caller's, for the same reason.
  static String percent(num value, {int? decimals, required String sign}) =>
      '${number(value, decimals: decimals)}$sign';

  /// A quantity with no grouping and no decimals, for counters that never get
  /// large: `3 رحلات`.
  static String count(num value) => number(value);


  /// ١٢٣٤ → 1234. Input normalisation only: it never decides how something is
  /// displayed, it makes what a person typed parseable.
  static String western(String input) {
    final StringBuffer buffer = StringBuffer();
    for (final int rune in input.runes) {
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(rune - 0x0660 + 0x30);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(rune - 0x06F0 + 0x30);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  /// A typed value with its digits normalised and its edges trimmed.
  static String normaliseInput(String input) => western(input).trim();

  /// Digits and a leading `+` only, in Latin: what a phone field must store.
  static String normalisePhone(String input) =>
      western(input).replaceAll(RegExp(r'[^0-9+]'), '');

  /// Re-reads the published numeral system. Called at startup beside the other
  /// admin-owned rows; any failure keeps Latin, which is the owner's default.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      if (row == null) return;
      final Object? value = row['value'];
      // The row may hold a bare JSON string ("arabic") or an object
      // ({"system":"arabic"}), because the panel writes what its card sends.
      final Object? raw = value is Map ? (value['system'] ?? value['value']) : value;
      setSystem(NumeralSystem.parse(raw));
    } catch (error) {
      // A missing row or an offline device keeps the owner's default; it must
      // never block startup.
      AppLogger.instance.warning('numbers: could not read $rowKey, keeping ${_system.code}',
          data: <String, Object?>{'error': '$error'});
    }
  }
}

/// Shorthand so a screen writes `quote.total.fmt(0)` instead of picking a
/// formatter. Every call lands in [Numbers], which is the point: the numeral
/// system is decided in one place, not at the call site.
extension NumberText on num {
  String fmt([int decimals = 0]) => Numbers.number(this, decimals: decimals);
}
