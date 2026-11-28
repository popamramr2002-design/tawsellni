import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';
import 'package:tawsellni/features/wallet/presentation/widgets/payment_method_selector.dart';

import 'package:material_ui/material_ui.dart';

/// Phase A — Step 5: the selector only shows what the admin enabled.
void main() {
  tearDown(() => FeatureFlags.setPaymentSelectorEnabled(false));

  Widget app({
    required Future<PaymentMethodsSnapshot> Function(Ref ref) load,
    String? selected,
    ValueChanged<String>? onSelected,
  }) =>
      ProviderScope(
        overrides: <Override>[
          paymentMethodsProvider.overrideWith(load),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PaymentMethodSelector(selected: selected, onSelected: onSelected),
          ),
        ),
      );

  testWidgets('with the flag off it renders nothing at all', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(false);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(PaymentMethodSelector.widgetKey)), findsNothing);
    expect(find.text('طريقة الدفع'), findsNothing);
  });

  testWidgets('with the flag on it lists only the enabled methods',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(
          const PaymentMethodsSnapshot(
            enabled: <String>{'cash', 'wallet'},
            source: 'app_settings_columns',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('payment-method-cash')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-wallet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-visa')), findsNothing);
    expect(find.text('فودافون كاش'), findsNothing);
  });

  testWidgets('all fifteen methods appear when all are enabled',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNWidgets(15));
    for (final PaymentMethodOption option in PaymentMethodCatalog.all) {
      expect(find.byKey(ValueKey<String>('payment-method-${option.code}')), findsOneWidget);
    }
  });

  testWidgets('an empty enabled set falls back to the built-in methods',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(
          const PaymentMethodsSnapshot(enabled: <String>{}, source: 'app_settings_columns'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // An empty admin list used to leave the rider with no way to pay at all, so
    // the selector keeps a small built-in set on screen instead.
    expect(find.byKey(const ValueKey<String>('payment-method-cash')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-wallet')), findsOneWidget);
    expect(find.byType(ChoiceChip), findsWidgets);
  });

  testWidgets('the loading state shows a progress bar', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    final Completer<PaymentMethodsSnapshot> completer = Completer<PaymentMethodsSnapshot>();
    await tester.pumpWidget(app(load: (_) => completer.future));
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    completer.complete(PaymentMethodsSnapshot.all);
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a failed load still offers the fallback methods', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.error(Exception('offline'))),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('payment-methods-error')), findsOneWidget);
    for (final String code in PaymentMethodSelector.fallbackCodes) {
      expect(find.byKey(ValueKey<String>('payment-method-$code')), findsOneWidget);
    }
  });

  testWidgets('every one of the fifteen methods can be picked',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    final List<String> picked = <String>[];
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all),
        onSelected: picked.add,
      ),
    );
    await tester.pumpAndSettle();

    for (final PaymentMethodOption option in PaymentMethodCatalog.all) {
      await tester.tap(find.byKey(ValueKey<String>('payment-method-${option.code}')));
      await tester.pumpAndSettle();
    }

    expect(picked, PaymentMethodCatalog.all.map((PaymentMethodOption o) => o.code).toList());
  });

  testWidgets('tapping a chip reports its code', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    final List<String> picked = <String>[];
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all),
        onSelected: picked.add,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('payment-method-instapay')));
    await tester.pumpAndSettle();

    expect(picked, <String>['instapay']);
  });

  testWidgets('the selected method is highlighted', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all),
        selected: 'cash',
      ),
    );
    await tester.pumpAndSettle();

    final ChoiceChip cash =
        tester.widget<ChoiceChip>(find.byKey(const ValueKey<String>('payment-method-cash')));
    final ChoiceChip visa =
        tester.widget<ChoiceChip>(find.byKey(const ValueKey<String>('payment-method-visa')));
    expect(cash.selected, isTrue);
    expect(visa.selected, isFalse);
  });

  testWidgets('the catalogue and the repository codes agree',
      (WidgetTester tester) async {
    expect(
      PaymentMethodCatalog.all.map((PaymentMethodOption o) => o.code).toList(),
      PaymentMethodsSnapshot.codes,
    );
    expect(PaymentMethodCatalog.forCode('cash')!.label, 'كاش');
    expect(PaymentMethodCatalog.forCode('nope'), isNull);
  });
}
