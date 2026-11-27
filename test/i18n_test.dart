import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';

/// F11.2 — structure only: the ARB files parse, metadata is ignored and the
/// direction follows the language.
void main() {
  group('AppLocalizations', () {
    test('both ARB files are valid and hold the starter keys', () {
      for (final String code in <String>['ar', 'en']) {
        final String raw = File('lib/l10n/app_$code.arb').readAsStringSync();
        final Map<String, String> values = AppLocalizations.parseArb(raw);
        expect(values['appName'], isNotEmpty);
        expect(values['retry'], isNotEmpty);
        expect(values['femaleDriverRequired'], isNotEmpty);
        expect(values.containsKey('@@locale'), isFalse);
        expect(values.keys.any((String k) => k.startsWith('@')), isFalse);
      }
    });

    test('lookup falls back to Arabic and direction follows the locale', () {
      final AppLocalizations en =
          AppLocalizations.fromMap(AppLocalizations.english, <String, String>{'retry': 'Retry'});
      expect(en.t('retry'), 'Retry');
      expect(en.t('sosSent'), 'تم إرسال التنبيه');
      expect(en.t('missing_key'), 'missing_key');
      expect(AppLocalizations.directionOf(AppLocalizations.arabic), TextDirection.rtl);
      expect(AppLocalizations.directionOf(AppLocalizations.english), TextDirection.ltr);
    });
  });
}
