import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/core/format/numbers.dart';

/// What each numeral system actually prints, pinned.
///
/// Two defects found in review are the reason this file exists:
///  * a trip count interpolated straight into a string, so it stayed Latin while
///    everything around it was Arabic-Indic;
///  * `#` in the fraction pattern, which dropped trailing zeros and turned
///    `0.0 كم` into `0 كم` — the same number, a different sentence.
void main() {
  tearDown(() => Numbers.setSystem(NumeralSystem.latin));

  group('latin', () {
    setUp(() => Numbers.setSystem(NumeralSystem.latin));

    test('money keeps two decimals and the currency mark', () {
      expect(Numbers.money(1500.5), '1,500.50 ج.م');
      expect(Numbers.money(47), '47.00 ج.م');
      expect(Numbers.money(47, compact: true), '47 ج.م');
    });

    test('fixed fraction digits never collapse', () {
      expect(Numbers.number(0, decimals: 1), '0.0');
      expect(Numbers.number(0.0, decimals: 1), '0.0');
      expect(Numbers.number(12.5, decimals: 1), '12.5');
      expect(Numbers.number(18.5, decimals: 2), '18.50');
      expect(Numbers.number(0, decimals: 2), '0.00');
    });

    test('a distance of zero still reads as a distance', () {
      expect(Numbers.distance(0, unit: 'كم'), '0.0 كم');
      expect(Numbers.distance(12.44, unit: 'كم'), '12.4 كم');
    });

    test('grouping and counts', () {
      expect(Numbers.number(1234567), '1,234,567');
      expect(Numbers.count(200), '200');
      expect(Numbers.percent(12, decimals: 0, sign: '٪'), '12٪');
    });
  });

  group('the currency mark follows the UI language', () {
    test('Arabic prints ج.م, English prints EGP, from one entry', () {
      // AppLocalizations owns the language; AppConfig owns both forms. No second
      // formatter, no second setting.
      expect(AppConfig.currencySymbolFor(isArabic: true), 'ج.م');
      expect(AppConfig.currencySymbolFor(isArabic: false), 'EGP');
      expect(Numbers.money(1500.5), '1,500.50 ج.م');
      expect(
        Numbers.money(1500.5, symbol: AppConfig.currencySymbolFor(isArabic: false)),
        '1,500.50 EGP',
      );
    });
  });

  group('arabic', () {
    setUp(() => Numbers.setSystem(NumeralSystem.arabic));

    test('every digit converts, including the ones inside a sentence', () {
      expect(Numbers.money(1500.5), '١,٥٠٠.٥٠ ج.م');
      expect(Numbers.count(0), '٠');
      expect(Numbers.count(200), '٢٠٠');
      expect(Numbers.number(0, decimals: 1), '٠.٠');
      expect(Numbers.distance(0, unit: 'كم'), '٠.٠ كم');
    });

    test('separators are the ones the font can draw', () {
      // Tajawal has no U+066B or U+066C, so the formatter uses . and , with
      // Arabic-Indic digits. number_font_coverage_test.dart proves the glyphs
      // exist; this proves which characters are emitted.
      final String money = Numbers.money(12500.75);
      expect(money.contains('\u066B'), isFalse);
      expect(money.contains('\u066C'), isFalse);
      expect(money.contains('.'), isTrue);
      expect(money.contains(','), isTrue);
    });

    test('switching back restores Latin for every call', () {
      Numbers.setSystem(NumeralSystem.latin);
      expect(Numbers.count(200), '200');
      expect(Numbers.money(0), '0.00 ج.م');
    });
  });
}
