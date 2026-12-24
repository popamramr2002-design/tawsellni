import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/core/widgets/state_views.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/shipping/presentation/shipping_booking_screen.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'support/ship_harness.dart';
import 'support/payment_picker.dart';

Future<void> _pumpScreen(WidgetTester tester, ProviderContainer container) async {
  useTallScreen(tester);
  await tester.pumpWidget(shipApp(const ShippingBookingScreen(), container));
  await tester.pumpAndSettle();
}

void _pickRoute(ProviderContainer container, {required RidePlace to}) {
  final ShipmentBookingController controller = container.read(shipBookingProvider.notifier);
  controller.setFrom(maadi());
  controller.setTo(to);
}

bool _ctaEnabled(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byKey(const ValueKey<String>('ship-cta'))).enabled;

CheckboxListTile _addOn(WidgetTester tester, String key) =>
    tester.widget<CheckboxListTile>(find.byKey(ValueKey<String>('ship-addon-$key')));

void main() {
  testWidgets('renders the four package sizes and the two route fields',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);

    expect(find.byKey(const ValueKey<String>(ShippingBookingScreen.screenKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-size-dropdown')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-from-field')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-to-field')), findsOneWidget);
    expect(find.text('شحن وتوصيل'), findsOneWidget);
  });

  testWidgets('the CTA is disabled with a hint before a route is picked',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);

    expect(_ctaEnabled(tester), isFalse);
    expect(find.byKey(const ValueKey<String>('ship-cta-hint')), findsOneWidget);
    expect(find.text('اختر نقطة الانطلاق والوجهة أولًا'), findsOneWidget);
    expect(container.read(shipTierProvider), isNull);
  });

  testWidgets('an intra route shows the intra badge and four freight vehicles',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();

    expect(container.read(shipTierProvider), RideTier.intra);
    expect(
      find.byKey(ValueKey<String>('tier-badge-${RideTier.intra.label}')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('ship-eta')), findsOneWidget);
    for (final String key in <String>['car', 'quarter_ton', 'half_ton', 'truck']) {
      expect(find.byKey(ValueKey<String>('ship-vehicle-$key')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('ship-vehicle-motorcycle')), findsNothing);
  });

  testWidgets('an inter route swaps to the four heavy vehicles',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: nasrCity());
    await tester.pumpAndSettle();

    expect(container.read(shipTierProvider), RideTier.inter);
    expect(find.text('بين الأحياء'), findsOneWidget);
    for (final String key in <String>['car', 'quarter_ton', 'half_ton', 'truck']) {
      expect(find.byKey(ValueKey<String>('ship-vehicle-$key')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('ship-vehicle-motorcycle')), findsNothing);
  });

  testWidgets('a travel route shows three long-haul vehicles',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: dokki());
    await tester.pumpAndSettle();

    expect(container.read(shipTierProvider), RideTier.travel);
    expect(find.text('بين المحافظات'), findsOneWidget);
    expect(container.read(shipVehiclesProvider).length, 4);
    expect(find.byKey(const ValueKey<String>('ship-vehicle-truck')), findsOneWidget);
  });

  testWidgets('insurance and proof of delivery are on by default',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();

    expect(_addOn(tester, 'insurance').value, isTrue);
    expect(_addOn(tester, 'proof').value, isTrue);
    expect(_addOn(tester, 'cooling').value, isFalse);
  });

  testWidgets('ticking cooling raises the total and the CTA label',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();

    final double before = container.read(shipQuoteProvider)!.total;
    await tester.tap(find.byKey(const ValueKey<String>('ship-addon-cooling')));
    await tester.pumpAndSettle();

    final double after = container.read(shipQuoteProvider)!.total;
    expect(after, greaterThan(before));
    expect(container.read(shipBookingProvider).addOnKeys, contains('cooling'));
    expect(find.text('اطلب الشحن ${after.toStringAsFixed(0)} ج'), findsOneWidget);
  });

  testWidgets('express delivery is offered inside the city only',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-addon-express')), findsOneWidget);

    _pickRoute(container, to: nasrCity());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-addon-express')), findsNothing);
  });

  testWidgets('cash on delivery is offered between areas only',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-addon-cod')), findsNothing);

    _pickRoute(container, to: nasrCity());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-addon-cod')), findsOneWidget);
  });

  testWidgets('the price card lists the lines and the total',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ship-price-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-total')), findsOneWidget);
    final ShipQuote quote = container.read(shipQuoteProvider)!;
    expect(find.text('${quote.total.toStringAsFixed(0)} ج'), findsWidgets);
    // The section header and the price line share the same copy.
    expect(find.text('خدمات إضافية'), findsWidgets);
  });

  testWidgets('cash is preselected after a route, and the vehicle is not',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();

    // The controller never leaves the method empty: a parcel that was never
    // touched still books. The vehicle is the one thing it does not answer for.
    expect(container.read(shipBookingProvider).paymentMethod, isNotNull);
    expect(_ctaEnabled(tester), isFalse);
    expect(find.byKey(const ValueKey<String>('ship-cta-hint')), findsOneWidget);
    final Text hint = tester.widget<Text>(find.byKey(const ValueKey<String>('ship-cta-hint')));
    expect(hint.data, 'اختر مركبة الشحن');

    chooseShipVehicle(container);
    await tester.pumpAndSettle();

    expect(_ctaEnabled(tester), isTrue);
    expect(find.byKey(const ValueKey<String>('ship-cta-hint')), findsNothing);

    await pickPaymentMethod(tester, 'wallet');

    expect(container.read(shipBookingProvider).paymentMethod, 'wallet');
    expect(_ctaEnabled(tester), isTrue);
  });

  testWidgets('a scheduled shipment needs a slot before ordering',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpScreen(tester, container);
    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();
    await pickPaymentMethod(tester, 'cash');

    await tester.tap(find.byKey(const ValueKey<String>('ship-schedule-later')));
    await tester.pumpAndSettle();

    expect(container.read(shipBookingProvider).scheduleMode, ShipScheduleMode.scheduled);
    expect(_ctaEnabled(tester), isFalse);
    expect(find.text('اختر موعد الاستلام للشحنة المجدولة'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ship-schedule-slot-1')));
    await tester.pumpAndSettle();

    expect(container.read(shipBookingProvider).scheduledAt, isNotNull);
    expect(_ctaEnabled(tester), isTrue);
  });

  testWidgets('an empty governorate list shows the empty state',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer(governorates: ShipGovernorates.empty);
    await _pumpScreen(tester, container);

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('لا توجد مناطق شحن مفعّلة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-cta')), findsNothing);
  });

  testWidgets('a failed governorate load shows the error state with retry',
      (WidgetTester tester) async {
    final ProviderContainer container = shipContainer(governorates: ShipGovernorates.error);
    await _pumpScreen(tester, container);

    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });

  testWidgets('the loading state shows the skeleton before the form',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = shipContainer(governorates: ShipGovernorates.loading);
    await tester.pumpWidget(shipApp(const ShippingBookingScreen(), container));
    await tester.pump();

    expect(find.byType(LoadingSkeleton), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-cta')), findsNothing);
  });

  testWidgets('ordering creates a pending shipment and opens tracking',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await tester.pumpWidget(shipRouterApp(const ShippingBookingScreen(), container));
    await tester.pumpAndSettle();

    _pickRoute(container, to: maadiStreet());
    await tester.pumpAndSettle();
    chooseShipVehicle(container);
    await tester.pumpAndSettle();
    await pickPaymentMethod(tester, 'cash');
    await tester.tap(find.byKey(const ValueKey<String>('ship-cta')));
    await tester.pumpAndSettle();

    expect(find.text('ship-tracking-marker-demo-ship-1'), findsOneWidget);
    final Shipment created = repository.shipmentById('demo-ship-1')!;
    expect(created.status, ShipmentStatus.pending);
    expect(created.vehicleKey, 'car');
    expect(created.paymentMethod, 'cash');
    expect(created.addOnKeys, containsAll(<String>['insurance', 'proof']));
    expect(container.read(shipBookingProvider).hasRoute, isFalse);
  });
}
