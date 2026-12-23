import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/widgets/state_views.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/shipping/presentation/ship_tracking_screen.dart';
import 'package:tawsellni/features/shipping/presentation/widgets/ship_map.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'support/ship_harness.dart';

Future<void> _pumpTracking(
  WidgetTester tester,
  ProviderContainer container,
  String id,
) async {
  useTallScreen(tester);
  await tester.pumpWidget(shipApp(ShipTrackingScreen(shipmentId: id), container));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an intra parcel shows three checkpoints and no carrier yet',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);

    expect(find.byKey(const ValueKey<String>(ShipTrackingScreen.screenKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-status')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-timeline')), findsOneWidget);
    expect(find.text('بانتظار الناقل'), findsWidgets);
    expect(find.text('في الطريق'), findsOneWidget);
    expect(find.text('تم التسليم'), findsOneWidget);
    expect(find.text('في مركز الفرز'), findsNothing);
    expect(find.byKey(const ValueKey<String>('ship-carrier-card')), findsNothing);
  });

  testWidgets('inter freight shows six checkpoints and the carrier card',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, interShipmentId);

    expect(find.text('تم استلام الشحنة'), findsOneWidget);
    expect(find.text('في الطريق'), findsWidgets);
    expect(find.text('في مركز الفرز'), findsOneWidget);
    expect(find.text('خارج للتسليم'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-carrier-card')), findsOneWidget);
    expect(find.text('محمود السيد'), findsOneWidget);
    expect(find.text('إيسوزو دينا • ط ر 512'), findsOneWidget);
  });

  testWidgets('draws the schematic map when tiles are switched off',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, interShipmentId);

    expect(find.byKey(const ValueKey<String>(ShipMap.fallbackKey)), findsOneWidget);
  });

  testWidgets('advancing an intra parcel updates the status badge',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);

    repository.advance(intraShipmentId);
    await tester.pumpAndSettle();

    expect(repository.shipmentById(intraShipmentId)?.status, ShipmentStatus.inTransit);
    expect(find.text('في الطريق'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('ship-carrier-card')), findsOneWidget);
  });

  testWidgets('a delivered freight shipment shows the photo and the signature',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, interShipmentId);

    for (int i = 0; i < 3; i++) {
      repository.advance(interShipmentId);
    }
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ship-proof-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-proof-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-proof-signature')), findsOneWidget);
    expect(find.text('تم التسليم'), findsWidgets);
  });

  testWidgets('a delivered intra parcel has a photo but no signature',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);

    repository.advance(intraShipmentId);
    repository.advance(intraShipmentId);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ship-proof-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-proof-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-proof-signature')), findsNothing);
    expect(find.byKey(const ValueKey<String>('ship-cancel')), findsNothing);
  });

  testWidgets('cancel is offered while pending and withdrawn in transit',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);
    expect(find.byKey(const ValueKey<String>('ship-cancel')), findsOneWidget);

    repository.advance(intraShipmentId);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-cancel')), findsNothing);

    repository.advance(intraShipmentId);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ship-cancel')), findsNothing);
  });

  testWidgets('cancelling a shipment marks it cancelled', (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);

    await tester.tap(find.byKey(const ValueKey<String>('ship-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم، الإلغاء'));
    await tester.pumpAndSettle();

    expect(repository.shipmentById(intraShipmentId)?.status, ShipmentStatus.cancelled);
    expect(find.text('ملغية'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('ship-cancel')), findsNothing);
  });

  testWidgets('the support button opens the support screen', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await tester.pumpWidget(
      shipRouterApp(const ShipTrackingScreen(shipmentId: interShipmentId), container),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('ship-support')));
    await tester.pumpAndSettle();

    expect(find.text('support-marker'), findsOneWidget);
  });

  testWidgets('an unknown shipment id shows the empty state', (WidgetTester tester) async {
    final ProviderContainer container = shipContainer();
    await _pumpTracking(tester, container, 'missing');

    expect(find.text('لا توجد شحنة بهذا المعرّف'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-timeline')), findsNothing);
  });

  testWidgets('a stream error shows the error state with a retry', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        shipmentRepositoryProvider.overrideWithValue(DemoShipmentRepository()),
        // The screen reads the live provider (stream + poll fallback); this
        // override replaces both paths with a failing stream.
        shipmentLiveProvider('bad')
            .overrideWith((Ref ref) => Stream<Shipment?>.error(StateError('offline'))),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(shipApp(const ShipTrackingScreen(shipmentId: 'bad'), container));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('retry-button')), findsOneWidget);
  });

  testWidgets('a stream that never emits keeps the loading skeleton',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final StreamController<Shipment?> controller = StreamController<Shipment?>();
    addTearDown(controller.close);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        shipmentRepositoryProvider.overrideWithValue(DemoShipmentRepository()),
        shipmentLiveProvider('slow').overrideWith((Ref ref) => controller.stream),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(shipApp(const ShipTrackingScreen(shipmentId: 'slow'), container));
    await tester.pump();

    expect(find.byType(LoadingSkeleton), findsOneWidget);
  });

  testWidgets('the captain sees the recipient and delivery address',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final Shipment shipment = await repository.createShipment(
      ShipmentBookingDraft(
        from: maadiStreet(),
        to: maadiStreet(label: 'شارع 9، المعادي'),
        tier: RideTier.intra,
        size: ShipmentSize.small,
        vehicleKey: 'bike',
        vehicleLabel: 'دراجة',
        paymentMethod: 'cash',
        quote: const ShipQuote(
          sizeFee: 5,
          distanceFee: 15,
          addOnsFee: 0,
          codFee: 0,
          tierMultiplier: 1,
          serviceFee: 5,
          total: 25,
          distanceKm: 0.4,
        ),
        senderName: 'أحمد علي',
        senderPhone: '01000000001',
        recipientName: 'منى حسن',
        recipientPhone: '01000000002',
        building: '12',
        apartment: '4',
        floor: '3',
        deliveryNotes: 'اتصل قبل الوصول',
      ),
    );
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, shipment.id);

    expect(find.byKey(const ValueKey<String>('ship-contacts-card')), findsOneWidget);
    expect(find.text('منى حسن'), findsOneWidget);
    expect(find.text('01000000002'), findsOneWidget);
    expect(find.textContaining('مبنى 12'), findsOneWidget);
    expect(find.textContaining('دور 3'), findsOneWidget);
    expect(find.textContaining('شقة 4'), findsOneWidget);
    expect(find.text('اتصل قبل الوصول'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-recipient-call')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-recipient-whatsapp')), findsOneWidget);
  });

  testWidgets('the price of the shipment is on the status card',
      (WidgetTester tester) async {
    final DemoShipmentRepository repository = DemoShipmentRepository();
    addTearDown(repository.dispose);
    final ProviderContainer container = shipContainer(repository: repository);
    await _pumpTracking(tester, container, intraShipmentId);

    expect(find.byKey(const ValueKey<String>('ship-price')), findsOneWidget);
    expect(find.text('68 ج'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-scheduled')), findsNothing);
  });
}
