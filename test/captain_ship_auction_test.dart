import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ship_requests_screen.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// K2.3 — the captain's auction feed.
Shipment offer({
  String id = 'ship-offer-1',
  ShipmentPaymentChannel channel = ShipmentPaymentChannel.wallet,
  double price = 68,
}) =>
    Shipment(
      id: id,
      status: ShipmentStatus.pending,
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
      paymentMethod: 'cash',
      price: price,
      recipientName: 'منى حسن',
      recipientPhone: '01000000002',
      building: '12',
      floor: '3',
      paymentChannel: channel,
      paymentStatus: channel == ShipmentPaymentChannel.cod
          ? ShipmentPaymentStatus.codToCarrier
          : ShipmentPaymentStatus.pending,
      codAmount: channel == ShipmentPaymentChannel.cod ? price : null,
    );

/// Accept that records the call and answers whatever the test needs.
class RecordingShipmentRepository extends DemoShipmentRepository {
  RecordingShipmentRepository({this.outcome = const ShipmentActionOutcome(ok: true)});

  final ShipmentActionOutcome outcome;
  final List<String> accepted = <String>[];

  @override
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId) async {
    accepted.add(shipmentId);
    return outcome;
  }
}

void main() {
  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2400);
    await tester.pumpWidget(captainDrawerApp(const CaptainShipRequestsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('an empty auction keeps the honest empty state', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pump(tester, container);

    expect(find.text(testL10n.t('captain_ship_empty')), findsOneWidget);
    expect(find.text(testL10n.t('captain_ship_empty_hint')), findsOneWidget);
  });

  testWidgets('an available parcel shows its route, recipient and price',
      (WidgetTester tester) async {
    final ProviderContainer container =
        captainDrawerContainer(availableShipments: <Shipment>[offer()]);
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('ship-request-ship-offer-1')), findsOneWidget);
    expect(find.text('المعادي، القاهرة'), findsOneWidget);
    expect(find.text('شارع 9، المعادي'), findsOneWidget);
    expect(find.text('68 ج'), findsOneWidget);
    expect(find.textContaining('المستلم: منى حسن'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')), findsOneWidget);
  });

  testWidgets('the payment badge separates wallet from COD', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[
        offer(id: 'wallet-offer'),
        offer(id: 'cod-offer', channel: ShipmentPaymentChannel.cod),
      ],
    );
    await pump(tester, container);

    expect(find.text('محفظة الكابتن'), findsOneWidget);
    expect(find.text('الدفع عند الاستلام'), findsOneWidget);
  });

  testWidgets('accepting asks for confirmation with the amount', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[offer()],
      shipmentRepository: RecordingShipmentRepository(),
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('ستُخصم 68 ج من محفظتك'), findsOneWidget);
    expect(find.text('نعم، اقبل'), findsOneWidget);
  });

  testWidgets('a COD offer is confirmed with the cash amount, not a deduction',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[offer(channel: ShipmentPaymentChannel.cod)],
      shipmentRepository: RecordingShipmentRepository(),
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('ستستلم 68 ج من المستلم'), findsOneWidget);
    expect(find.textContaining('ستُخصم'), findsNothing);
  });

  testWidgets('confirming the dialog accepts and opens the tracking screen',
      (WidgetTester tester) async {
    final RecordingShipmentRepository repository = RecordingShipmentRepository();
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[offer()],
      shipmentRepository: repository,
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم، اقبل'));
    await tester.pumpAndSettle();

    expect(repository.accepted, <String>['ship-offer-1']);
    expect(find.text('marker-ship-tracking-ship-offer-1'), findsOneWidget);
  });

  testWidgets('a lost race shows an error and stays on the feed',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[offer()],
      shipmentRepository: RecordingShipmentRepository(
        outcome: const ShipmentActionOutcome(error: 'shipment_not_available'),
      ),
    );
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم، اقبل'));
    await tester.pumpAndSettle();

    expect(find.text('تم إسناد الشحنة إلى كابتن آخر'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-request-ship-offer-1')), findsOneWidget);
    expect(find.textContaining('marker-ship-tracking'), findsNothing);
  });

  testWidgets('the assigned tab explains where accepted parcels went',
      (WidgetTester tester) async {
    final ProviderContainer container =
        captainDrawerContainer(availableShipments: <Shipment>[offer()]);
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('captain-ship-filter-assigned')));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد شحنات في هذا التبويب'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-request-ship-offer-1')), findsNothing);
  });
}
