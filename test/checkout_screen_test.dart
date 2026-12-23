import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/coupon_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/checkout_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

import 'support/grocery_harness.dart';
import 'support/payment_picker.dart';

GroceryProduct demo(String id) => DemoGroceryRepository.demoProducts
    .firstWhere((GroceryProduct p) => p.id == id);

PrimaryButton payButton(WidgetTester tester) => tester.widget<PrimaryButton>(
    find.byKey(const ValueKey<String>('checkout-pay-cta')));

Future<void> pumpCheckout(
    WidgetTester tester, ProviderContainer container) async {
  useTallScreen(tester, height: 2000);
  await tester.pumpWidget(groceryRouterApp(const CheckoutScreen(), container));
  await tester.pump();
}

void main() {
  testWidgets('shows the default address, payment chips and totals',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    expect(find.byKey(const ValueKey<String>('checkout-address-card')),
        findsOneWidget);
    expect(find.text('البيت'), findsOneWidget);
    // One combo field now opens the methods instead of painting them all.
    expect(find.byKey(const ValueKey<String>('payment-method-field')),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('payment-method-field')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('payment-method-cash')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('payment-method-wallet')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('payment-method-cash')));
    await tester.pumpAndSettle();
    // 37 + 15 + 0 = 52 (طازة's service fee is 0).
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('checkout-total')))
          .data,
      '52 ج.م',
    );
    expect(payButton(tester).enabled, isTrue);
  });

  testWidgets('an empty cart keeps the CTA disabled',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    await pumpCheckout(tester, container);

    expect(payButton(tester).enabled, isFalse);
    // Nothing to deliver, so no delivery/service fee and no total.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('checkout-total')))
          .data,
      '0 ج.م',
    );
  });

  testWidgets('the address sheet changes the delivery address',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCheckout(tester, container);

    await tester
        .tap(find.byKey(const ValueKey<String>('checkout-change-address')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey<String>('address-choice-a-work')));
    await tester.pumpAndSettle();

    expect(container.read(checkoutProvider).address?.id, 'a-work');
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('checkout-address-details')))
          .data,
      contains('مدينة نصر'),
    );
  });

  testWidgets('choosing "مجدول" opens the date picker',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCheckout(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('checkout-slot-later')));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('a scheduled day without a window keeps the CTA disabled',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCheckout(tester, container);

    container
        .read(checkoutProvider.notifier)
        .scheduleDate(DateTime(2026, 12, 1));
    await tester.pump();

    expect(
        find.byKey(const ValueKey<String>('checkout-slot-1')), findsOneWidget);
    expect(payButton(tester).enabled, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('checkout-slot-2')));
    await tester.pump();

    expect(payButton(tester).enabled, isTrue);
    expect(container.read(checkoutProvider).slotLabel, '12 م — 4 م');
  });

  testWidgets('picking another payment method updates the draft',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCheckout(tester, container);

    await pickPaymentMethod(tester, 'wallet');

    expect(container.read(checkoutProvider).paymentMethod, 'wallet');
  });

  testWidgets(
      'placing the order sends the draft, clears the cart and navigates',
      (WidgetTester tester) async {
    final RecordingGroceryRepository repository = RecordingGroceryRepository();
    final ProviderContainer container =
        groceryContainer(repository: repository);
    // 37 ج.م is below every code's minimum, so nothing can be applied: the
    // coupon now comes from `validate_promo`, not from a local list.
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    await tester.enterText(
      find.byKey(const ValueKey<String>('checkout-notes')),
      'اتصل عند الوصول',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('checkout-pay-cta')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(repository.drafts, hasLength(1));
    final GroceryOrderDraft draft = repository.drafts.single;
    expect(draft.items.single.qty, 2);
    expect(draft.paymentMethod, 'cash');
    expect(draft.notes, 'اتصل عند الوصول');
    expect(draft.couponCode, isNull,
        reason: 'below the coupon minimum, so no discount');
    expect(container.read(groceryCartProvider).isEmpty, isTrue);
    // Tracking is shipped, so the rider lands on the order rather than back on
    // the storefront.
    expect(find.text('order-marker'), findsOneWidget);
  });

  testWidgets('a failing order keeps the cart and shows the error',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer(
      repository: FailingGroceryRepository(failOrder: true),
    );
    container.read(groceryCartProvider.notifier).add(demo(tomatoId));
    await pumpCheckout(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('checkout-pay-cta')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(
        find.byKey(const ValueKey<String>('checkout-error')), findsOneWidget);
    // Inline error plus the toast carry the same message.
    expect(find.text('تعذّر إنشاء الطلب.'), findsWidgets);
    expect(container.read(groceryCartProvider).isNotEmpty, isTrue);
  });

  testWidgets('the discount reaches the draft when the coupon qualifies',
      (WidgetTester tester) async {
    final RecordingGroceryRepository repository = RecordingGroceryRepository();
    final ProviderContainer container =
        groceryContainer(repository: repository);
    container
        .read(groceryCartProvider.notifier)
        .add(demo(tomatoId), qty: 6); // 111
    container.read(appliedCouponProvider.notifier).apply(
          await _quote(container, 111),
        );
    await pumpCheckout(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('checkout-pay-cta')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(repository.drafts.single.discount, closeTo(11.1, 0.001));
    expect(repository.drafts.single.couponCode, 'TAWSEL10');
    // 3 less than before: طازة's service fee is 0, not the old literal 3.
    expect(repository.drafts.single.total, closeTo(114.9, 0.001));
  });
}

/// The quote the repository returns for `TAWSEL10` at [subtotal].
Future<Coupon> _quote(ProviderContainer container, double subtotal) => container
    .read(groceryRepositoryProvider)
    .validateCoupon('TAWSEL10', subtotal: subtotal);
