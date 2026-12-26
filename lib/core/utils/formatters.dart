import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../config/app_config.dart';
import '../format/numbers.dart';
import '../l10n/locale_controller.dart';

/// Money, in the numeral system the admin published.
///
/// Kept as the name every screen already calls, but it no longer formats
/// anything: it delegates to [Numbers], so there is one implementation of
/// "what does money look like" in the app rather than two that can drift.
class Money {
  const Money._();

  static String format(num value, {bool withCurrency = true, bool compact = false}) =>
      Numbers.money(value, withCurrency: withCurrency, compact: compact);

  static String label(num value) => Numbers.money(value, compact: true);

  static num round(num value) => (value * 100).round() / 100;
}

/// What a person typed, as ASCII digits.
///
/// An Arabic keyboard offers ٠١٢٣٤٥٦٧٨٩. The phone field used to strip them
/// with `[^0-9]` and then call the field empty, so a customer who typed his
/// number the way his keyboard offered it was told «أدخل رقم الهاتف» and could
/// not sign in at all. Persian digits (۰۱۲۳۴۵۶۷۸۹) map the same way.
///
/// Nothing here converts text *out*: phone numbers, OTP codes and ids stay
/// Latin on purpose (see `core/format/numbers.dart`).
abstract final class Digits {
  const Digits._();

  static String latin(String raw) {
    final StringBuffer out = StringBuffer();
    for (final int code in raw.runes) {
      if (code >= 0x0660 && code <= 0x0669) {
        out.writeCharCode(code - 0x0660 + 0x30);
      } else if (code >= 0x06F0 && code <= 0x06F9) {
        out.writeCharCode(code - 0x06F0 + 0x30);
      } else {
        out.writeCharCode(code);
      }
    }
    return out.toString();
  }

  /// ASCII digits only, with the Arabic-Indic and Persian forms mapped first.
  static String only(String raw) =>
      latin(raw).replaceAll(RegExp(r'[^0-9]'), '');
}

class Dates {
  const Dates._();

  // Two decisions, from two owners, in one place: the language decides the
  // words (month names, weekday names), [Numbers] decides the digits.
  //
  // The digits are mapped explicitly rather than requested through the locale.
  // `ar_EG-u-nu-latn` looks like the clean way to say "Arabic words, Latin
  // digits", and it does work — sometimes. `intl` ships no numbering-system
  // data, so that tag resolves by fallback to whichever Arabic locale happened
  // to be loaded first: it printed 21 in one test file and ٢١ in another, from
  // the same code. A formatter that changes its answer with load order is worse
  // than either answer, so the words come from a locale that exists and the
  // digits are converted here, once, deterministically.
  static String get _wordsLocale =>
      LocalePreference.current.languageCode == 'en' ? 'en_US' : 'ar';

  static String _localized(String pattern, DateTime value) =>
      _inDigits(DateFormat(pattern, _wordsLocale).format(value.toLocal()));

  static String _inDigits(String text) {
    if (Numbers.system == NumeralSystem.arabic) {
      return text.replaceAllMapped(
        RegExp('[0-9]'),
        (Match m) => String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0x30 + 0x0660),
      );
    }
    return text.replaceAllMapped(
      RegExp('[\u0660-\u0669]'),
      (Match m) => String.fromCharCode(m.group(0)!.codeUnitAt(0) - 0x0660 + 0x30),
    );
  }

  /// «3:30 م» / «3:30 PM», in the published digits.
  static String time(DateTime value) => _localized('h:mm a', value);

  /// «22:39», 24-hour, in the published digits.
  ///
  /// A screen that builds its own `HH:mm` with `toString().padLeft` bypasses the
  /// number setting and prints Latin digits beside a price printed in
  /// Arabic-Indic ones — the split the owner saw on the tracking screen. Any
  /// number a person reads goes through here, so the setting applies to all of
  /// them or to none.
  static String clock24(DateTime value) {
    final DateTime v = value.toLocal();
    return _inDigits('${v.hour.toString().padLeft(2, '0')}:${v.minute.toString().padLeft(2, '0')}');
  }

  /// «24/12/2026», day-first, in the published digits.
  static String dateShort(DateTime value) {
    final DateTime v = value.toLocal();
    return _inDigits('${v.day.toString().padLeft(2, '0')}/'
        '${v.month.toString().padLeft(2, '0')}/${v.year}');
  }

  /// «الاثنين 21 ديسمبر»
  /// The weekday on its own — «الأحد». A kitchen's week is a list of these, and
  /// «الأحد ٢٥ ديسمبر» in a column of seven is noise.
  static String weekday(DateTime value) => _localized('EEEE', value);

  /// Minutes after midnight as the clock she set it at: 18:00 reads «6:00 م».
  ///
  /// The date is a placeholder, not a fact: only the clock is formatted, so the
  /// value never carries a zone into the label.
  static String minutesOfDay(int minutes) {
    final int m = minutes.clamp(0, 24 * 60 - 1);
    return time(DateTime(2000, 1, 1, m ~/ 60, m % 60));
  }

  static String day(DateTime value) => _localized('EEEE d MMMM', value);

  /// «21 ديسمبر»
  static String dayShort(DateTime value) => _localized('d MMM', value);

  /// «21 ديسمبر 2026 - 3:30 م»
  static String full(DateTime value) => _localized('d MMM yyyy، h:mm a', value);

  /// «21 ديسمبر 2026»
  static String dayYear(DateTime value) => _localized('d MMMM yyyy', value);

  /// «ديسمبر 2026»
  static String monthYear(DateTime value) => _localized('MMMM yyyy', value);

  /// «الاثنين 21 ديسمبر 2026»
  static String dayFull(DateTime value) => _localized('EEEE d MMMM yyyy', value);

  /// Short scheduled label used by the home sheet and offer cards.
  /// «4 ديسمبر 2026، 11:40 ص» — a comma, not the locale's «في», which reads
  /// like prose and is three characters wider than a table column wants.
  static String dayTime(DateTime value) =>
      '${_localized('EEEE d MMMM', value)}، ${_localized('h:mm a', value)}';

  static String relative(DateTime value) {
    final Duration diff = DateTime.now().difference(value);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return 'منذ ${Numbers.number(diff.inMinutes)} دقيقة';
    if (diff.inHours < 24) return 'منذ ${Numbers.number(diff.inHours)} ساعة';
    if (diff.inDays == 1) return 'أمس';
    if (diff.inDays < 7) return 'منذ ${Numbers.number(diff.inDays)} يوم';
    return dayShort(value);
  }

  static String eta(int minutes) {
    if (minutes < 1) return 'أقل من دقيقة';
    if (minutes < 60) return '${Numbers.number(minutes)} دقيقة';
    final int hours = minutes ~/ 60;
    final int rest = minutes % 60;
    return rest == 0
        ? '${Numbers.number(hours)} ساعة'
        : '${Numbers.number(hours)} ساعة و${Numbers.number(rest)} دقيقة';
  }
}

class GeoMath {
  const GeoMath._();

  static const double _earthRadiusKm = 6371;

  /// Great-circle distance in kilometres, rounded to two decimals.
  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    final double dLat = _rad(lat2 - lat1);
    final double dLng = _rad(lng2 - lng1);
    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return double.parse((_earthRadiusKm * c).toStringAsFixed(2));
  }

  /// Road distance approximation (1.3x straight line) used until Directions API answers.
  static double roadKm(double lat1, double lng1, double lat2, double lng2) {
    return double.parse((haversineKm(lat1, lng1, lat2, lng2) * 1.3).toStringAsFixed(2));
  }

  /// Average Cairo traffic: ~22 km/h.
  static double estimateMinutes(double distanceKm) {
    return double.parse(((distanceKm / 22) * 60).toStringAsFixed(0));
  }

  static bool coversEgypt(double lat, double lng) =>
      lat > 22 && lat < 32 && lng > 24 && lng < 36;

  static double _rad(double deg) => deg * math.pi / 180;
}

class PhoneUtils {
  const PhoneUtils._();

  /// Returns an E.164 number without the leading "+" (e.g. 201012345678) or null.
  static String? normalise(String input) {
    final String digits = Digits.only(input);
    if (digits.startsWith('20') && digits.length == 12) return digits;
    if (digits.startsWith('0') && digits.length == 11) return '20${digits.substring(1)}';
    if (digits.length == 10) return '20$digits';
    return null;
  }

  /// The number as a person writes it: 01012345678, not 201012345678.
  ///
  /// Sign-in stores the account number in its international form, and the
  /// drawer printed that raw next to a header where every other screen prints
  /// the local form - the same number written two ways on two screens.
  static String local(String input) {
    final String digits = Digits.only(input);
    return digits.length == 12 && digits.startsWith('20')
        ? '0${digits.substring(2)}'
        : digits;
  }

  /// Formats a local 11-digit number for display: 0101 234 5678.
  static String pretty(String local) {
    final String digits = Digits.only(local);
    final String local11 = digits.length == 12 ? '0${digits.substring(2)}' : digits;
    if (local11.length != 11) return local11;
    return '${local11.substring(0, 4)} ${local11.substring(4, 7)} ${local11.substring(7)}';
  }
}

extension NumFormatting on num {
  String get egp => Money.format(this);
}

/// The short reference a person reads for an order («K-0007»).
///
/// The row's own `reference` column when it has one. A row written before that
/// column existed falls back to the tail of its id, never to the whole uuid: a
/// customer reads this out loud to a captain, and a uuid is a developer's
/// identifier that also does not fit the pill it is drawn in.
String orderRef(String id, String? reference) {
  final String ref = (reference ?? '').trim();
  if (ref.isNotEmpty) return ref;
  final String hex = id.replaceAll('-', '');
  if (hex.isEmpty) return '';
  final String tail = hex.length >= 4 ? hex.substring(hex.length - 4) : hex;
  return 'K-${tail.toUpperCase()}';
}
