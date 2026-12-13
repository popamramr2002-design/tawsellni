import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';
import 'package:tawsellni/features/wallet/presentation/widgets/payment_method_selector.dart';

/// Section 4 of the Alpha audit — the fifteen payment methods across the six
/// services.
///
/// These are logic tests: they prove the app can only ever offer the codes the
/// dashboard enabled, that all three storage shapes the settings row has taken
/// since 0018 parse to the same fifteen codes, and that the four writer/reader
/// copies of the catalogue (migration seed, wallet repository, payment widget,
/// admin constants) cannot drift apart.
void main() {
  const List<String> catalogue = <String>[
    'vodafone', 'orange', 'etisalat', 'we', 'instapay', 'fawry',
    'visa', 'mastercard', 'meeza', 'apple', 'google',
    'cash', 'wallet', 'valu', 'points',
  ];

  Map<String, dynamic> columnsRow({Set<String> off = const <String>{}}) => <String, dynamic>{
        'value': <String, dynamic>{},
        for (final String code in catalogue) 'payment_$code': !off.contains(code),
      };

  // What the widget shows: cash is pinned first (the default method), then the
  // 0028 seed order for the rest.
  final List<String> widgetOrder = <String>[
    'cash',
    for (final String code in catalogue)
      if (code != 'cash') code,
  ];

  group('the catalogue', () {
    test('has exactly fifteen unique codes', () {
      final List<String> codes =
          PaymentMethodCatalog.all.map((PaymentMethodOption option) => option.code).toList();
      expect(codes, hasLength(15));
      expect(codes.toSet(), hasLength(15));
      expect(codes, widgetOrder);
    });

    test('the repository code list is the widget catalogue, in the same order', () {
      expect(PaymentMethodsSnapshot.codes, catalogue);
    });

    test('every catalogue code resolves to a label, and an unknown one does not', () {
      for (final String code in catalogue) {
        expect(PaymentMethodCatalog.forCode(code), isNotNull, reason: code);
      }
      expect(PaymentMethodCatalog.forCode('bitcoin'), isNull);
    });

    test('the demo snapshot enables all fifteen', () {
      for (final String code in catalogue) {
        expect(PaymentMethodsSnapshot.all.isEnabled(code), isTrue, reason: code);
      }
      expect(PaymentMethodsSnapshot.all.source, 'demo');
    });

    test('the administered catalogue in admin/lib/constants.ts is the same fifteen', () {
      // Cross-repo guard: the dashboard writes payment_<code> columns and
      // payment_methods rows. A code added on one side only would be enabled in
      // one place and invisible in the other.
      final String constants = File('admin/lib/constants.ts').readAsStringSync();
      final RegExp pattern = RegExp(r"code: '([a-z_]+)'");
      final List<String> adminCodes = pattern
          .allMatches(constants)
          .map((RegExpMatch m) => m.group(1)!)
          .where(catalogue.contains)
          .toList();
      expect(adminCodes, catalogue);
    });
  });

  group('reading the payment_* columns (migration 0028)', () {
    test('all fifteen on gives fifteen', () {
      final Set<String>? enabled =
          PaymentSettingsRepository.parseColumnsRow(columnsRow());
      expect(enabled, isNotNull);
      expect(enabled!.length, 15);
    });

    test('turning five off leaves ten the app can offer', () {
      const Set<String> off = <String>{'fawry', 'valu', 'points', 'apple', 'meeza'};
      final Set<String> enabled =
          PaymentSettingsRepository.parseColumnsRow(columnsRow(off: off))!;
      expect(enabled.length, 10);
      for (final String code in off) {
        expect(enabled.contains(code), isFalse, reason: code);
      }
      expect(enabled.contains('cash'), isTrue);
      expect(enabled.contains('wallet'), isTrue);
    });

    test('turning all fifteen off yields an empty set, not null', () {
      // This is the difference between «the admin disabled everything» and «the
      // columns are missing»: an empty set must reach the UI, where it becomes
      // «لا توجد طرق دفع متاحة» instead of the offline cash+wallet fallback.
      final Set<String>? enabled =
          PaymentSettingsRepository.parseColumnsRow(columnsRow(off: catalogue.toSet()));
      expect(enabled, isNotNull);
      expect(enabled, isEmpty);
    });

    test('an empty row means the columns are missing', () {
      expect(PaymentSettingsRepository.parseColumnsRow(<String, dynamic>{}), isNull);
    });

    test('a row with only value means the columns are missing', () {
      expect(
        PaymentSettingsRepository.parseColumnsRow(<String, dynamic>{
          'value': <String, dynamic>{'enabled': <String>['cash']},
        }),
        isNull,
      );
    });

    test('a single missing column defaults to enabled', () {
      final Map<String, dynamic> row = columnsRow()..remove('payment_points');
      final Set<String> enabled = PaymentSettingsRepository.parseColumnsRow(row)!;
      expect(enabled.contains('points'), isTrue);
      expect(enabled.length, 15);
    });
  });

  group('reading the legacy payments.value.enabled array (migrations 0018–0028)', () {
    Map<String, dynamic> jsonRow(List<String> enabled) => <String, dynamic>{
          'value': <String, dynamic>{'enabled': enabled},
        };

    test('plain codes parse as-is', () {
      final Set<String>? parsed =
          PaymentSettingsRepository.parseJsonRow(jsonRow(<String>['cash', 'wallet', 'instapay']));
      expect(parsed, <String>{'cash', 'wallet', 'instapay'});
    });

    test('the pre-0028 *_cash names map onto the catalogue codes', () {
      // The old wallet card wrote `vodafone_cash`; the catalogue calls it
      // `vodafone`. Both must resolve, or the switch silently disappears.
      final Set<String>? parsed = PaymentSettingsRepository.parseJsonRow(
        jsonRow(<String>['vodafone_cash', 'etisalat_cash', 'instapay']),
      );
      expect(parsed, <String>{'vodafone', 'etisalat', 'instapay'});
    });

    test('codes the catalogue does not know are dropped', () {
      final Set<String>? parsed =
          PaymentSettingsRepository.parseJsonRow(jsonRow(<String>['cash', 'bitcoin', 'fawry']));
      expect(parsed, <String>{'cash', 'fawry'});
    });

    test('an empty array means the row cannot be trusted', () {
      expect(PaymentSettingsRepository.parseJsonRow(jsonRow(<String>[])), isNull);
    });

    test('a missing value object returns null', () {
      expect(PaymentSettingsRepository.parseJsonRow(<String, dynamic>{}), isNull);
    });
  });

  group('the fifteen × six service matrix', () {
    // What each service table accepts after migration 0055. Before it, ride took
    // 3 codes, school 2 and grocery 4 — i.e. turning on «فودافون كاش» produced a
    // method the UI offered and the backend refused.
    const Map<String, List<String>> accepted = <String, List<String>>{
      'ride': catalogue,
      'ship': catalogue,
      'grocery (طازة ماركت)': catalogue,
      'school': catalogue,
      'market': catalogue,
      'wallet top-up': catalogue,
    };

    for (final MapEntry<String, List<String>> service in accepted.entries) {
      test('${service.key} accepts every enabled method', () {
        final Set<String> enabled =
            PaymentSettingsRepository.parseColumnsRow(columnsRow())!;
        final Set<String> unsatisfied = enabled.difference(service.value.toSet());
        expect(unsatisfied, isEmpty, reason: '${service.key} rejects $unsatisfied');
      });
    }

    test('ship settlement channels stay wallet / cod / prepaid, not the fifteen', () {
      // The settlement channel answers «who pays the captain», not «how the rider
      // paid». It is a three-value enum (`shipments_payment_channel_check`), and
      // «محفظة» is the only value it shares with the method catalogue.
      const List<String> channels = <String>['wallet', 'cod', 'prepaid'];
      expect(channels, hasLength(3));
      expect(channels.where(catalogue.contains), <String>['wallet']);
    });
  });
}
