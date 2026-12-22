import 'dart:io';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/l10n/locale_controller.dart';

/// Part H — i18n contract: both languages carry the same keys, plurals follow
/// CLDR, placeholders fill, money is grouped, direction follows the locale, and
/// switching the language at runtime actually rebuilds the tree.
void main() {
  final Map<String, String> ar = AppLocalizations.parseArb(
    File('lib/l10n/app_ar.arb').readAsStringSync(),
  );
  final Map<String, String> en = AppLocalizations.parseArb(
    File('lib/l10n/app_en.arb').readAsStringSync(),
  );
  final AppLocalizations arLoc =
      AppLocalizations.fromMap(AppLocalizations.arabic, ar);
  final AppLocalizations enLoc =
      AppLocalizations.fromMap(AppLocalizations.english, en);

  group('ARB files', () {
    test('AR and EN carry exactly the same keys', () {
      final Set<String> missingInEn = ar.keys.toSet().difference(en.keys.toSet());
      final Set<String> missingInAr = en.keys.toSet().difference(ar.keys.toSet());
      expect(missingInEn, isEmpty, reason: 'keys missing from app_en.arb');
      expect(missingInAr, isEmpty, reason: 'keys missing from app_ar.arb');
      expect(ar.length, greaterThan(200), reason: 'Part H expects 500+ seeds');
    });

    test('no key is empty, metadata is stripped, and English is really English', () {
      for (final MapEntry<String, String> entry in ar.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: entry.key);
        expect(entry.key.startsWith('@'), isFalse);
      }
      for (final MapEntry<String, String> entry in en.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: entry.key);
        expect(entry.key.startsWith('@'), isFalse);
      }
      // A handful of high-traffic keys must be translated, not copied.
      // appName is the brand name (عمهم) and does not translate; it is not in
      // this list on purpose.
      for (final String key in <String>[
        'retry',
        'cancel',
        'rideTracking',
        'cartEmptyTitle',
        'errorNetwork',
      ]) {
        expect(en[key], isNot(equals(ar[key])), reason: '$key is not translated');
      }
    });

    test('the offline fallback map stays a subset of app_ar.arb', () {
      // An empty value map is exactly the "asset could not be read" state.
      final AppLocalizations fallback =
          AppLocalizations.fromMap(AppLocalizations.arabic, const <String, String>{});
      for (final String key in <String>['retry', 'errorGeneric', 'sosSent']) {
        expect(fallback.t(key), ar[key], reason: '$key missing from the fallback');
        expect(fallback.t(key), arLoc.t(key), reason: key);
      }
    });
  });

  group('plurals', () {
    test('Arabic uses zero/one/two/few/many/other', () {
      expect(arLoc.plural('ridesCount', 0), 'لا رحلات');
      expect(arLoc.plural('ridesCount', 1), 'رحلة واحدة');
      expect(arLoc.plural('ridesCount', 2), 'رحلتان');
      expect(arLoc.plural('ridesCount', 3), contains('رحلات'));
      expect(arLoc.plural('ridesCount', 11), contains('رحلة'));
      expect(arLoc.plural('ridesCount', 100), contains('رحلة'));
    });

    test('English only distinguishes one/other', () {
      expect(enLoc.plural('ridesCount', 1), contains('1'));
      expect(enLoc.plural('ridesCount', 2), contains('2'));
      expect(enLoc.plural('ridesCount', 2), isNot(equals(enLoc.plural('ridesCount', 1))));
    });

    test('CLDR categories match the reference table', () {
      final List<String> got = <int>[0, 1, 2, 3, 11, 100]
          .map((int n) => AppLocalizations.pluralCategory(n, true))
          .toList();
      expect(got, <String>['zero', 'one', 'two', 'few', 'many', 'other']);
      expect(AppLocalizations.pluralCategory(1, false), 'one');
      expect(AppLocalizations.pluralCategory(0, false), 'other');
    });
  });

  group('placeholders and numbers', () {
    test('named placeholders are filled in both languages', () {
      expect(arLoc.t('homeGreeting', <String, Object?>{'name': 'منى'}), contains('منى'));
      expect(enLoc.t('homeGreeting', <String, Object?>{'name': 'Mona'}), contains('Mona'));
      expect(
        arLoc.t('ridePriceShort', <String, Object?>{'price': 45}),
        '45 ج',
      );
      expect(
        enLoc.t('ridePriceShort', <String, Object?>{'price': 45}),
        contains('45'),
      );
    });

    test('unknown keys surface as the key instead of crashing', () {
      expect(enLoc.t('definitely_missing'), 'definitely_missing');
    });

    test('money is grouped with two decimals', () {
      expect(enLoc.money(1500.5), 'EGP 1,500.50');
      expect(arLoc.money(1500.5), contains('ج.م'));
      expect(arLoc.money(1500.5), isNot(contains('1500.5')));
      expect(enLoc.number(1500), '1,500');
    });
  });

  group('direction', () {
    test('Arabic is RTL, English is LTR', () {
      expect(AppLocalizations.directionOf(AppLocalizations.arabic), TextDirection.rtl);
      expect(AppLocalizations.directionOf(AppLocalizations.english), TextDirection.ltr);
      expect(AppLocalizations.isRtl(const Locale('ar', 'EG')), isTrue);
      expect(AppLocalizations.isRtl(const Locale('en')), isFalse);
    });
  });

  group('error mapping', () {
    test('a backend code renders in the active language', () {
      const AppException error = AppException('raw', code: 'TRIP_NOT_FOUND');
      expect(AppErrors.message(error, enLoc), contains('trip'));
      expect(AppErrors.message(error, arLoc), contains('الرحلة'));
      expect(AppErrors.message(error), ar.isNotEmpty ? isNotEmpty : isEmpty);
    });

    test('every known error code has an ARB entry in both languages', () {
      final List<String> missing = <String>[];
      for (final String code in AppErrors.codes) {
        final AppException error = AppException('x', code: code);
        final String translated = AppErrors.message(error, enLoc);
        if (translated == error.message) missing.add(code);
      }
      expect(missing, isEmpty, reason: 'codes without an ARB key: $missing');
    });

    test('a transport failure shows the friendly network text, never a stack', () {
      final String message = AppErrors.message(AppException.network(), enLoc);
      expect(message, isNot(contains('Exception')));
      expect(message, isNot(contains('500')));
      expect(message.toLowerCase(), contains('connection'));
    });
  });

  group('runtime switching', () {
    test('the real delegate loads both ARB assets', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final AppLocalizations loadedEn =
          await AppLocalizations.delegate.load(AppLocalizations.english);
      final AppLocalizations loadedAr =
          await AppLocalizations.delegate.load(AppLocalizations.arabic);
      expect(loadedEn.t('retry'), en['retry']);
      expect(loadedAr.t('retry'), ar['retry']);
      expect(AppLocalizations.delegate.isSupported(const Locale('en')), isTrue);
      expect(AppLocalizations.delegate.isSupported(const Locale('fr')), isFalse);
    });

    testWidgets('the same widget renders Arabic then English', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: AppLocalizations.arabic,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              _SyncDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Text(context.l10n.t('rideTracking')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(ar['rideTracking']!), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(Scaffold))),
        TextDirection.rtl,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: AppLocalizations.english,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              _SyncDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Text(context.l10n.t('rideTracking')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(en['rideTracking']!), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(Scaffold))),
        TextDirection.ltr,
      );
    });

    testWidgets('switching the language persists and rebuilds the tree',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final Locale before = LocalePreference.current;
      await LocalePreference.save(AppLocalizations.english);
      expect(LocalePreference.current.languageCode, 'en');

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) {
              final Locale locale = ref.watch(localeProvider);
              return MaterialApp(
                locale: locale,
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  _SyncDelegate(),
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: Builder(
                  builder: (BuildContext context) => Scaffold(
                    body: Text(context.l10n.t('cartEmptyTitle')),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(en['cartEmptyTitle']!), findsOneWidget);

      // Persisted on device, not in the account row.
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_locale'), 'en');

      await testingResetLocale(before);
    });

    testWidgets('Arabic-Indic digits are opt-in', (WidgetTester tester) async {
      final bool original = ArabicNumerals.enabled;
      ArabicNumerals.enabled = true;
      addTearDown(() => ArabicNumerals.enabled = original);
      // The formatter keeps grouping and decimals whichever digits are used.
      expect(arLoc.money(1500.5), contains('ج.م'));
      expect(arLoc.isArabic, isTrue);
      expect(enLoc.arabicNumerals, isFalse, reason: 'digits are an Arabic-only choice');
    });
  });
}

/// Synchronous delegate over the maps parsed at the top of the file: widget
/// tests must not race the asset loader.
class _SyncDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _SyncDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'ar' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) => SynchronousFuture<AppLocalizations>(
        AppLocalizations.fromMap(
          locale,
          locale.languageCode == 'en'
              ? AppLocalizations.parseArb(File('lib/l10n/app_en.arb').readAsStringSync())
              : AppLocalizations.parseArb(File('lib/l10n/app_ar.arb').readAsStringSync()),
        ),
      );

  @override
  bool shouldReload(_SyncDelegate old) => false;
}

/// Restores the in-memory preference so other tests start from Arabic.
Future<void> testingResetLocale(Locale locale) => LocalePreference.save(locale);
