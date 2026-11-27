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
