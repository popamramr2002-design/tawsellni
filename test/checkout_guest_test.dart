import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/checkout_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';

import 'support/grocery_harness.dart';

/// The complaint this work started from: a guest could reach «إرسال الطلب» and
/// have the order refused. Now the checkout says what is missing before the
/// button, and the button cannot be pressed until it is there.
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
  testWidgets('a guest is told to sign in, and cannot press the button',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer(
      user: null,
      addresses: const <DeliveryAddress>[],
    );
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    expect(find.byKey(const ValueKey<String>('checkout-sign-in-card')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('checkout-sign-in')), findsOneWidget);
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('checkout-blocked-reason')))
          .data,
      'تسجيل الدخول مطلوب لإتمام الطلب.',
    );
    expect(payButton(tester).enabled, isFalse);
    expect(payButton(tester).onPressed, isNull);
  });

  testWidgets('a guest who taps anyway gets a sentence, not a failed order',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer(
      user: null,
      addresses: const <DeliveryAddress>[],
    );
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    // The guard in the controller is the second line of defence: the screen
    // refuses the tap, and the draft refuses to be built without a session.
    expect(
        await container.read(checkoutProvider.notifier).placeOrder(), isNull);
    expect(
      container.read(checkoutProvider).error,
      'تسجيل الدخول مطلوب لإرسال الطلب على عنوانك، والسواق هيكلمك عليه.',
    );
    expect(container.read(groceryCartProvider).isEmpty, isFalse);
  });

  testWidgets('a signed-in rider with an empty book is asked for an address',
      (WidgetTester tester) async {
    final ProviderContainer container =
        groceryContainer(addresses: const <DeliveryAddress>[]);
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    expect(find.byKey(const ValueKey<String>('checkout-sign-in-card')),
        findsNothing);
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('checkout-blocked-reason')))
          .data,
      'عنوان التوصيل مطلوب لإتمام الطلب.',
    );
    expect(payButton(tester).enabled, isFalse);
    // The way out is on the screen: the address card offers to add one.
    expect(find.text('إضافة'), findsWidgets);
  });

  testWidgets(
      'with an address and a number the button works and the order carries them',
      (WidgetTester tester) async {
    final ProviderContainer container = groceryContainer();
    container.read(groceryCartProvider.notifier).add(demo(tomatoId), qty: 2);
    await pumpCheckout(tester, container);

    expect(find.byKey(const ValueKey<String>('checkout-blocked-reason')),
        findsNothing);
    expect(payButton(tester).enabled, isTrue);
    // The default address is preselected, label first.
    expect(find.text('البيت'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('checkout-phone-01012345678')),
        findsOneWidget);
    expect(container.read(checkoutProvider).contactPhone, '01012345678');
  });
}
