import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/presentation/ship_tracking_screen.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'support/ship_harness.dart';

/// K2.4 / K3.2 — the settlement banner on the tracking screen.
Shipment settlement({
  required ShipmentPaymentStatus status,
  ShipmentPaymentChannel? channel = ShipmentPaymentChannel.wallet,
  String carrierId = 'captain-1',
  DateTime? deadline,
  double price = 120,
  double? codAmount,
}) =>
    Shipment(
      id: 'ship-banner',
      status: ShipmentStatus.inTransit,
      tier: RideTier.intra,
      size: ShipmentSize.small,
      from: const RidePlace(
        label: 'المعادي، القاهرة',
        lat: 29.9603,
        lng: 31.2569,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-maadi',
      ),
      to: const RidePlace(
        label: 'شارع 9، المعادي',
        lat: 29.9580,
        lng: 31.2600,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-maadi',
      ),
      vehicleKey: 'bike',
      vehicleLabel: 'دراجة',
      price: price,
      carrierId: carrierId,
      paymentStatus: status,
      paymentChannel: channel,
      paymentDeadline: deadline,
      codAmount: codAmount,
    );

Future<void> pumpBanner(
  WidgetTester tester,
  Shipment shipment, {
  required bool captain,
}) async {
  useTallScreen(tester);
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      shipmentRepositoryProvider.overrideWithValue(DemoShipmentRepository()),
      mapTilesEnabledProvider.overrideWithValue(false),
      shipmentLiveProvider(shipment.id)
          .overrideWith((Ref ref) => Stream<Shipment?>.value(shipment)),
      currentUserProvider.overrideWithValue(
        captain
            ? const AppUser(id: 'captain-1', phone: '01000000001', role: UserRole.captain)
            : const AppUser(id: 'rider-1', phone: '01000000002'),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(shipApp(ShipTrackingScreen(shipmentId: shipment.id), container));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a captain in the grace window sees the countdown and the pay button',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.pending,
        deadline: DateTime.now().add(const Duration(minutes: 12)),
      ),
      captain: true,
    );

    expect(find.byKey(const ValueKey<String>('ship-payment-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-payment-countdown')), findsOneWidget);
    expect(find.textContaining('متبقٍ'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-pay-now')), findsOneWidget);
  });

  testWidgets('the rider only reads that the payment is pending', (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.pending,
        deadline: DateTime.now().add(const Duration(minutes: 12)),
      ),
      captain: false,
    );

    expect(find.text('بانتظار دفع الكابتن لقيمة الشحنة.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-pay-now')), findsNothing);
  });

  testWidgets('a lapsed deadline is stated plainly', (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.pending,
        deadline: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
      captain: true,
    );

    expect(find.textContaining('انتهت المهلة'), findsOneWidget);
  });

  testWidgets('a COD parcel offers the captain the collect button',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.codToCarrier,
        channel: ShipmentPaymentChannel.cod,
        codAmount: 68,
        price: 68,
      ),
      captain: true,
    );

    expect(find.text('الدفع عند الاستلام: 68 ج'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-cod-collect')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-pay-now')), findsNothing);
  });

  testWidgets('the rider sees the COD amount but no collect button',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.codToCarrier,
        channel: ShipmentPaymentChannel.cod,
        codAmount: 68,
        price: 68,
      ),
      captain: false,
    );

    expect(find.textContaining('سيدفع المستلم 68 ج'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-cod-collect')), findsNothing);
  });

  testWidgets('a paid parcel shows the confirmation instead of actions',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(status: ShipmentPaymentStatus.paidToPlatform),
      captain: true,
    );

    expect(find.text('قيمة الشحنة مدفوعة للمنصة.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-pay-now')), findsNothing);
  });

  testWidgets('a collected COD parcel shows the cash and the commission',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(
        status: ShipmentPaymentStatus.codCollected,
        channel: ShipmentPaymentChannel.cod,
        codAmount: 100,
        price: 100,
      ).copyWith(platformFee: 15),
      captain: true,
    );

    expect(find.textContaining('تم تحصيل 100 ج نقدًا'), findsOneWidget);
    expect(find.textContaining('عمولة المنصة 15 ج'), findsOneWidget);
  });

  testWidgets('a parcel with no settlement channel shows no banner',
      (WidgetTester tester) async {
    await pumpBanner(
      tester,
      settlement(status: ShipmentPaymentStatus.pending, channel: null),
      captain: true,
    );

    expect(find.byKey(const ValueKey<String>('ship-payment-banner')), findsNothing);
  });
}
