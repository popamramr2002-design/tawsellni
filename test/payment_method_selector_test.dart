import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';
import 'package:tawsellni/features/wallet/presentation/widgets/payment_method_selector.dart';

import 'package:material_ui/material_ui.dart';

/// Phase A — Step 5: the selector only shows what the admin enabled, inside one
/// combo field instead of a wall of chips.
void main() {
  tearDown(() {
    FeatureFlags.setPaymentSelectorEnabled(false);
    FeatureFlags.setCardPaymentsEnabled(false);
  });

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
            body: PaymentMethodSelector(
              selected: selected,
              onSelected: onSelected ?? (_) {},
            ),
          ),
        ),
      );

  /// Opens the method picker sheet (the combo field's popup).
  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>(PaymentMethodSelector.fieldKey)));
    await tester.pumpAndSettle();
  }

  testWidgets('with the flag off it renders nothing at all', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(false);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(PaymentMethodSelector.widgetKey)), findsNothing);
    expect(find.text('طريقة الدفع'), findsNothing);
  });

  testWidgets('the screen keeps one field, not fifteen chips', (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(PaymentMethodSelector.fieldKey)), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byKey(const ValueKey<String>('payment-method-cash')), findsNothing);
  });

  testWidgets('the picker lists only the enabled methods for this request',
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
    await openPicker(tester);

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
    await openPicker(tester);

    // The first rows are on screen; the rest are reached by scrolling the sheet.
    expect(find.byKey(const ValueKey<String>('payment-method-vodafone')), findsOneWidget);
    final Finder last = find.byKey(const ValueKey<String>('payment-method-points'));
    await tester.scrollUntilVisible(last, 120, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
  });

  testWidgets('an empty enabled set shows the contact-support message',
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

    // The admin switched every method off: the rider gets a clear answer, not
    // an invented list the platform will not accept.
    expect(find.byKey(const ValueKey<String>('payment-methods-empty')), findsOneWidget);
    expect(find.text('لا توجد طرق دفع متاحة — تواصل مع الدعم'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(PaymentMethodSelector.fieldKey)), findsNothing);
  });

  testWidgets('the offline fallback is cash and wallet only',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.error(Exception('offline'))),
    );
    await tester.pumpAndSettle();
    await openPicker(tester);

    expect(PaymentMethodSelector.fallbackCodes, <String>['cash', 'wallet']);
    expect(find.byKey(const ValueKey<String>('payment-method-cash')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-wallet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-visa')), findsNothing);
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

    expect(find.byKey(const ValueKey<String>('payment-methods-error')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>(PaymentMethodSelector.fieldKey)),
      findsOneWidget,
    );
    await openPicker(tester);
    for (final String code in PaymentMethodSelector.fallbackCodes) {
      expect(find.byKey(ValueKey<String>('payment-method-$code')), findsOneWidget);
    }
  });

  testWidgets('every offered method can be picked',
      (WidgetTester tester) async {
    // A tall surface so the whole picker sheet is on screen at once.
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FeatureFlags.setPaymentSelectorEnabled(true);
    final List<String> picked = <String>[];
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all),
        onSelected: picked.add,
      ),
    );
    await tester.pumpAndSettle();

    for (final PaymentMethodOption option in PaymentMethodCatalog.visible()) {
      await openPicker(tester);
      final Finder row = find.byKey(ValueKey<String>('payment-method-${option.code}'));
      await tester.scrollUntilVisible(row, 120, scrollable: find.byType(Scrollable).last);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    expect(picked, PaymentMethodCatalog.visible().map((PaymentMethodOption o) => o.code).toList());
  });

  testWidgets('card rows are hidden while card payments are off',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    FeatureFlags.setCardPaymentsEnabled(false);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();
    await openPicker(tester);
    // Paymob is postponed: the three card rows must not promise a payment the
    // app cannot take.
    for (final String code in <String>['visa', 'mastercard', 'meeza']) {
      expect(find.byKey(ValueKey<String>('payment-method-$code')), findsNothing,
          reason: code);
    }
    expect(find.byKey(const ValueKey<String>('payment-method-cash')), findsOneWidget);
  });

  testWidgets('card rows return when card payments are turned on',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FeatureFlags.setPaymentSelectorEnabled(true);
    FeatureFlags.setCardPaymentsEnabled(true);
    await tester.pumpWidget(
      app(load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all)),
    );
    await tester.pumpAndSettle();
    await openPicker(tester);
    final Finder visaRow = find.byKey(const ValueKey<String>('payment-method-visa'));
    await tester.scrollUntilVisible(visaRow, 120, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    // The admin row `card_payments_enabled` brings them back with no code change.
    expect(visaRow, findsOneWidget);
  });

  testWidgets('an admin who enabled only card methods gets the honest line',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    FeatureFlags.setCardPaymentsEnabled(false);
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(
          const PaymentMethodsSnapshot(
            enabled: <String>{'visa', 'mastercard'},
            source: 'app_settings_columns',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('payment-methods-empty')), findsOneWidget);
    // One honest line, not the generic "no methods" message: the admin did
    // enable a method, this build just cannot take it yet.
    expect(find.textContaining('البطاقة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(PaymentMethodSelector.fieldKey)), findsNothing);
  });

  testWidgets('picking a method reports its code and shows it in the field',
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
    await openPicker(tester);

    await tester.tap(find.byKey(const ValueKey<String>('payment-method-instapay')));
    await tester.pumpAndSettle();

    expect(picked, <String>['instapay']);
  });

  testWidgets('the selected method is shown on the field and ticked in the picker',
      (WidgetTester tester) async {
    FeatureFlags.setPaymentSelectorEnabled(true);
    await tester.pumpWidget(
      app(
        load: (_) => Future<PaymentMethodsSnapshot>.value(PaymentMethodsSnapshot.all),
        selected: 'cash',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('كاش'), findsOneWidget);
    expect(find.text('اختر طريقة الدفع'), findsNothing);

    await openPicker(tester);
    final Finder cash = find.byKey(const ValueKey<String>('payment-method-cash'));
    await tester.scrollUntilVisible(cash, 120, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: cash, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('the catalogue and the repository codes agree',
      (WidgetTester tester) async {
    // Same fifteen codes; the screen decides the display order (cash first),
    // the repository only lists which codes exist.
    expect(PaymentMethodCatalog.all.length, PaymentMethodsSnapshot.codes.length);
    expect(
      PaymentMethodCatalog.all.map((PaymentMethodOption o) => o.code).toSet(),
      PaymentMethodsSnapshot.codes.toSet(),
    );
    expect(PaymentMethodCatalog.forCode('cash')!.label, 'كاش');
    expect(PaymentMethodCatalog.forCode('nope'), isNull);
  });

  group('the fifteen methods of migration 0028', () {
    for (final PaymentMethodOption option in PaymentMethodCatalog.all) {
      test('${option.code} is in the catalogue with a label', () {
        expect(PaymentMethodCatalog.forCode(option.code), same(option));
        expect(option.label.trim(), isNotEmpty);
      });
    }
  });
}
