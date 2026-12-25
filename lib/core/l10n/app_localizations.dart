import 'dart:convert';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'app_ar_strings.dart';
import '../format/numbers.dart';
import '../config/app_config.dart';

/// Codegen-free localisation (F11.2, completed in Part H).
///
/// The ARB files in `lib/l10n/` are the single source of truth and are shipped
/// as assets; the delegate loads the matching file and hands out a plain map.
/// Keeping `gen-l10n` out of the build means `flutter test` and `flutter build`
/// need no extra step, while screens still get one API:
///
/// ```dart
/// Text(context.l10n.t('rideRequestRide'))
/// Text(context.l10n.t('greeting', <String, Object?>{'name': user.name}))
/// Text(context.l10n.plural('ridesCount', trips.length))
/// Text(context.l10n.money(order.total))
/// ```
///
/// Strings support two ICU forms, both resolved at runtime:
///   * `{name}` placeholders;
///   * `{count, plural, one{…} other{# …}}` — categories `zero`, `one`, `two`,
///     `few`, `many`, `other` (Arabic uses all six; English only `one`/`other`).
///
/// `#` inside a plural branch is replaced by the formatted count.
class AppLocalizations {
  const AppLocalizations(this.locale, this._values);

  final Locale locale;
  final Map<String, String> _values;

  static const Locale arabic = Locale('ar', 'EG');
  static const Locale english = Locale('en');

  static const List<Locale> supportedLocales = <Locale>[arabic, english];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      const AppLocalizations(arabic, kArabicStrings);

  static AppLocalizations fromMap(Locale locale, Map<String, String> values) =>
      AppLocalizations(locale, values);

  bool get isArabic => locale.languageCode == 'ar';

  /// Whether numbers are rendered in Arabic-Indic digits. Read from the device
  /// preference so a user who prefers `١٢٣` gets it everywhere, including the
  /// money formatter, without each screen asking.
  bool get arabicNumerals => isArabic && ArabicNumerals.enabled;

  /// Looks a key up and fills placeholders. Unknown keys return the key itself
  /// so a missing translation shows up in tests instead of crashing a screen.
  String t(String key, [Map<String, Object?>? args]) {
    final String raw = _values[key] ?? kArabicStrings[key] ?? key;
    return _resolve(raw, args ?? const <String, Object?>{});
  }

  /// Plural-aware lookup. `count` is also exposed to the branch as `{count}`
  /// and as `#`, and formatted with the locale's grouping.
  String plural(String key, num count, {Map<String, Object?>? args}) {
    final Map<String, Object?> all = <String, Object?>{
      ...?args,
      'count': count,
    };
    return t(key, all);
  }

  /// `1,500.50 ج.م` in Arabic, `EGP 1,500.50` in English — never `1500.5`.
  String money(num amount) =>
      Numbers.money(amount, symbol: AppConfig.currencySymbolFor(isArabic: isArabic));

  /// Whole numbers with grouping (`1,500`), digits per [arabicNumerals].
  String number(num value) => Numbers.number(value);

  /// A phone number stays in Latin digits: `٠١٠…` cannot be dialled or copied
  /// into most keyboards, and the backend stores Latin digits.
  String phone(String value) => value;

  /// Reads both ARB files once so [delegate]'s `load` can answer synchronously.
  /// Called from `test/flutter_test_config.dart`; production keeps the async
  /// path because the first frame already shows a splash, not an empty screen.
  static Future<void> preload() async {
    for (final String code in <String>['ar', 'en']) {
      if (_cache.containsKey(code)) continue;
      final String raw = await rootBundle.loadString('lib/l10n/app_$code.arb');
      _cache[code] = parseArb(raw);
    }
  }

  static final Map<String, Map<String, String>> _cache =
      <String, Map<String, String>>{};

  static bool isRtl(Locale locale) => locale.languageCode == 'ar';

  static TextDirection directionOf(Locale locale) =>
      isRtl(locale) ? TextDirection.rtl : TextDirection.ltr;

  /// Strips `@key` metadata entries and keeps only real strings.
  static Map<String, String> parseArb(String raw) {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) return const <String, String>{};
    return <String, String>{
      for (final MapEntry<Object?, Object?> entry in decoded.entries)
        if (!'${entry.key}'.startsWith('@') && entry.value is String)
          '${entry.key}': entry.value! as String,
    };
  }

  String _resolve(String raw, Map<String, Object?> args) {
    // Plural: `{count, plural, …}` anywhere in the string.
    const String pluralOpen = '{count, plural,';
    final int at = raw.indexOf(pluralOpen);
    if (at != -1) {
      final num count = args['count'] is num ? args['count']! as num : 0;
      final int close = _matchingBrace(raw, at);
      if (close != -1) {
        final String branches = raw.substring(at + pluralOpen.length, close);
        final Map<String, String> parsed = _parseBranches(branches);
        final String category = pluralCategory(count, isArabic);
        final String branch =
            parsed[category] ?? parsed['other'] ?? parsed.values.first;
        final String withCount = branch.replaceAll(
          '#',
          Numbers.number(count),
        );
        final String head = raw.substring(0, at);
        final String tail = raw.substring(close + 1);
        return _resolve('$head$withCount$tail', args);
      }
    }
    // Simple `{name}` placeholders.
    String out = raw;
    for (final MapEntry<String, Object?> e in args.entries) {
      if (e.key == 'count') {
        final String shown = Numbers.number((e.value as num?) ?? 0);
        out = out.replaceAll('{count}', shown);
      } else {
        out = out.replaceAll('{${e.key}}', '${e.value}');
      }
    }
    // A value that was not supplied renders as nothing, never as `{amount}`.
    //
    // The caller is a screen; the string can end up on a printed receipt or in a
    // WhatsApp message. `هتحصّل {amount} ج من العميل` with the braces showing is
    // worse than the same line with a gap in it, because one of them looks like
    // a bug in the app and the other looks like a missing number. A missing
    // value is a caller's mistake and it should be invisible to the customer, so
    // it is stripped here rather than trusted to every call site.
    if (out.contains('{')) {
      out = out.replaceAll(RegExp(r'\{[A-Za-z0-9_]+\}'), '');
      // The space the missing value leaves behind, collapsed. One space is kept:
      // some strings are written with a leading one on purpose.
      out = out.replaceAll(RegExp(r'  +'), ' ');
    }
    return out;
  }

  /// Index of the `}` closing the `{` at [open], counting nesting.
  static int _matchingBrace(String s, int open) {
    int depth = 0;
    for (int i = open; i < s.length; i++) {
      if (s[i] == '{') depth++;
      if (s[i] == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  /// Splits `zero{…} one{…} other{…}` into a map, ignoring spaces between arms.
  static Map<String, String> _parseBranches(String body) {
    final Map<String, String> out = <String, String>{};
    int i = 0;
    while (i < body.length) {
      while (i < body.length && (body[i] == ' ' || body[i] == ',')) {
        i++;
      }
      final int nameStart = i;
      while (i < body.length && body[i] != '{') {
        i++;
      }
      if (i >= body.length) break;
      final String name = body.substring(nameStart, i).trim();
      final int close = _matchingBrace(body, i);
      if (close == -1) break;
      out[name] = body.substring(i + 1, close);
      i = close + 1;
    }
    return out;
  }

  /// CLDR cardinal categories for the two shipped locales.
  static String pluralCategory(num count, bool arabic) {
    final int n = count.abs().round();
    if (!arabic) return n == 1 ? 'one' : 'other';
    if (n == 0) return 'zero';
    if (n == 1) return 'one';
    if (n == 2) return 'two';
    final int mod100 = n % 100;
    if (mod100 >= 3 && mod100 <= 10) return 'few';
    if (mod100 >= 11 && mod100 <= 99) return 'many';
    return 'other';
  }

}

/// Device preference: Arabic-Indic numerals on or off. Kept in memory only here
/// (the delegate has no async access); [ArabicNumeralsPrefs] persists it and
/// flips this flag.
class ArabicNumerals {
  ArabicNumerals._();

  static bool enabled = false;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'ar' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) async {
    final String code = locale.languageCode == 'en' ? 'en' : 'ar';
    // Preloaded (tests, warm restart) → resolve inside the same frame, so a
    // single `pump()` is enough and screens never flash an empty box.
    final Map<String, String>? cached = AppLocalizations._cache[code];
    if (cached != null) {
      return SynchronousFuture<AppLocalizations>(AppLocalizations(locale, cached));
    }
    try {
      final String raw = await rootBundle.loadString('lib/l10n/app_$code.arb');
      final Map<String, String> values = AppLocalizations.parseArb(raw);
      AppLocalizations._cache[code] = values;
      return AppLocalizations(locale, values);
    } catch (_) {
      // A missing asset must not block the boot: fall back to Arabic strings.
      return AppLocalizations(locale, kArabicStrings);
    }
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
