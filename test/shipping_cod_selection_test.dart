import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/presentation/shipping_booking_screen.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';

import 'support/payment_picker.dart';
import 'support/ship_harness.dart';

/// K3.1 — who pays for the parcel, chosen on the booking form.
void main() {
  void pickRoute(ProviderContainer container) {
    final ShipmentBookingController controller = container.read(shipBookingProvider.notifier);
    controller.setFrom(maadi());
    controller.setTo(maadiStreet());
  }

  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallScreen(tester);
    await tester.pumpWidget(shipApp(const ShippingBookingScreen(), container));
    await tester.pumpAndSettle();
  }

  testWidgets('the captain wallet is the default settlement', (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await pump(tester, container);

    expect(container.read(shipBookingProvider).paymentChannel, ShipmentPaymentChannel.wallet);
    expect(find.byKey(const ValueKey<String>('ship-settlement-wallet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-settlement-cod')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-settlement-note')), findsNothing);
  });

  testWidgets('choosing COD stores it and states who pays', (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('ship-settlement-cod')));
    await tester.pumpAndSettle();

    expect(container.read(shipBookingProvider).paymentChannel, ShipmentPaymentChannel.cod);
  });

  testWidgets('the COD note shows the frozen amount once a route exists',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await pump(tester, container);

    pickRoute(container);
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('ship-settlement-cod')));
    await tester.pumpAndSettle();

    final double total = container.read(shipQuoteProvider)!.total;
    expect(find.byKey(const ValueKey<String>('ship-settlement-note')), findsOneWidget);
    expect(
      find.text('سيدفع المستلم ${total.toStringAsFixed(0)} ج للمندوب عند التسليم'),
      findsOneWidget,
    );
  });

  testWidgets('switching back to the wallet clears the COD note',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await pump(tester, container);

    pickRoute(container);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('ship-settlement-cod')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('ship-settlement-wallet')));
    await tester.pumpAndSettle();

    expect(container.read(shipBookingProvider).paymentChannel, ShipmentPaymentChannel.wallet);
    expect(find.byKey(const ValueKey<String>('ship-settlement-note')), findsNothing);
  });

  testWidgets('ordering with COD stores cod_to_carrier, not a platform payment',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await tester.pumpWidget(shipRouterApp(const ShippingBookingScreen(), container));
    await tester.pumpAndSettle();

    pickRoute(container);
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('ship-settlement-cod')));
    await tester.pumpAndSettle();
    await pickPaymentMethod(tester, 'cash');
    final double total = container.read(shipQuoteProvider)!.total;

    await tester.tap(find.byKey(const ValueKey<String>('ship-cta')));
    await tester.pumpAndSettle();

    final Shipment created = repository.shipmentById('demo-ship-1')!;
    expect(created.paymentChannel, ShipmentPaymentChannel.cod);
    expect(created.paymentStatus, ShipmentPaymentStatus.codToCarrier);
    expect(created.codAmount, total);
    expect(created.price, total);
    expect(created.carrierId, isEmpty);
    expect(created.status, ShipmentStatus.pending);
  });

  testWidgets('COD is hidden when the admin turned cash off',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer(
      paymentMethods: const PaymentMethodsSnapshot(
        enabled: <String>{'wallet'},
        source: 'app_settings_columns',
      ),
    );
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('ship-settlement-wallet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-settlement-cod')), findsNothing);
    expect(container.read(shipBookingProvider).paymentChannel, ShipmentPaymentChannel.wallet);
  });

  testWidgets('a COD choice falls back to the wallet when cash is disabled',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer(
      paymentMethods: const PaymentMethodsSnapshot(
        enabled: <String>{'wallet'},
        source: 'app_settings_columns',
      ),
    );
    // Simulate a draft saved before the admin disabled cash.
    container.read(shipBookingProvider.notifier).setPaymentChannel(ShipmentPaymentChannel.cod);
    await pump(tester, container);

    expect(container.read(shipBookingProvider).paymentChannel, ShipmentPaymentChannel.wallet);
    expect(find.byKey(const ValueKey<String>('ship-settlement-cod')), findsNothing);
  });

  testWidgets('the default wallet order stays unpaid for the captain',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await tester.pumpWidget(shipRouterApp(const ShippingBookingScreen(), container));
    await tester.pumpAndSettle();

    pickRoute(container);
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();
    await pickPaymentMethod(tester, 'cash');
    await tester.tap(find.byKey(const ValueKey<String>('ship-cta')));
    await tester.pumpAndSettle();

    final Shipment created = repository.shipmentById('demo-ship-1')!;
    expect(created.paymentChannel, ShipmentPaymentChannel.wallet);
    expect(created.paymentStatus, ShipmentPaymentStatus.pending);
    expect(created.codAmount, isNull);
    // The rider's own method code is untouched by the settlement channel.
    expect(created.paymentMethod, 'cash');
  });
}
