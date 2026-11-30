import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';

/// Phase A — Step 4: the `payment_*` columns win, the JSONB row is the fallback
/// (tech_debt.md DEBT-003). Nothing reads this repository yet.
void main() {
  group('snapshot', () {
    test('the catalogue lists the fifteen codes of migration 0028', () {
      expect(PaymentMethodsSnapshot.codes.length, 15);
      expect(PaymentMethodsSnapshot.codes.first, 'vodafone');
      expect(PaymentMethodsSnapshot.codes.last, 'points');
      expect(PaymentMethodsSnapshot.all.enabled.length, 15);
      expect(PaymentMethodsSnapshot.all.source, 'demo');
    });

    test('isEnabled answers per code', () {
      const PaymentMethodsSnapshot snapshot = PaymentMethodsSnapshot(
        enabled: <String>{'cash', 'wallet'},
        source: 'app_settings_columns',
      );
      expect(snapshot.isEnabled('cash'), isTrue);
      expect(snapshot.isEnabled('visa'), isFalse);
    });
  });

  group('cache', () {
    test('is five minutes', () {
      expect(PaymentMethodsCache.ttl, const Duration(minutes: 5));
    });

    test('reuses a snapshot for four minutes and fifty-nine seconds', () {
      DateTime now = DateTime(2026, 11, 29, 12);
      final PaymentMethodsCache cache = PaymentMethodsCache(() => now);
      const PaymentMethodsSnapshot snapshot = PaymentMethodsSnapshot(
        enabled: <String>{'cash', 'wallet'},
        source: 'app_settings_columns',
      );

      expect(cache.read(), isNull);
      cache.write(snapshot);
      now = now.add(const Duration(minutes: 4, seconds: 59));
      expect(cache.read(), same(snapshot));
    });

    test('expires the snapshot once it is five minutes old', () {
      DateTime now = DateTime(2026, 11, 29, 12);
      final PaymentMethodsCache cache = PaymentMethodsCache(() => now);
      cache.write(PaymentMethodsSnapshot.all);

      now = now.add(const Duration(minutes: 5));
      expect(cache.read(), isNull);
    });

    test('clear drops the snapshot immediately', () {
      final PaymentMethodsCache cache = PaymentMethodsCache(() => DateTime(2026, 11, 29, 12));
      cache.write(PaymentMethodsSnapshot.all);
      expect(cache.read(), isNotNull);

      cache.clear();
      expect(cache.read(), isNull);
    });
  });

  group('columns source', () {
    test('reads the boolean columns', () {
      final Set<String>? enabled = PaymentSettingsRepository.parseColumnsRow(<String, dynamic>{
        'payment_vodafone': true,
        'payment_visa': false,
        'payment_cash': true,
      });
      expect(enabled, isNotNull);
      expect(enabled!.contains('vodafone'), isTrue);
      expect(enabled.contains('visa'), isFalse);
      expect(enabled.contains('cash'), isTrue);
      // A column missing from the row keeps its default (true).
      expect(enabled.contains('points'), isTrue);
    });

    test('a row without any payment column falls through to the JSONB source', () {
      expect(PaymentSettingsRepository.parseColumnsRow(<String, dynamic>{'value': 1}), isNull);
      expect(PaymentSettingsRepository.parseColumnsRow(<String, dynamic>{}), isNull);
    });
  });

  group('jsonb fallback', () {
    test('maps the shipped snake_case codes onto the catalogue', () {
      final Set<String>? enabled = PaymentSettingsRepository.parseJsonRow(<String, dynamic>{
        'value': <String, dynamic>{
          'enabled': <String>['vodafone_cash', 'etisalat_cash', 'instapay'],
        },
      });
      expect(enabled, <String>{'vodafone', 'etisalat', 'instapay'});
    });

    test('drops unknown codes and an empty array', () {
      expect(
        PaymentSettingsRepository.parseJsonRow(<String, dynamic>{
          'value': <String, dynamic>{
            'enabled': <String>['vodafone', 'bitcoin'],
          },
        }),
        <String>{'vodafone'},
      );
      expect(
        PaymentSettingsRepository.parseJsonRow(<String, dynamic>{
          'value': <String, dynamic>{'enabled': <String>[]},
        }),
        isNull,
      );
      expect(PaymentSettingsRepository.parseJsonRow(<String, dynamic>{}), isNull);
    });
  });
}
