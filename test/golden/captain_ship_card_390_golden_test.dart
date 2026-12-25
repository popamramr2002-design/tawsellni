@Tags(<String>['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ship_requests_screen.dart';
import 'package:tawsellni/features/order_call/presentation/order_call_button.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';

import '../support/captain_drawer_harness.dart';
import 'golden_harness.dart';

/// The parcel a captain decides on, at phone width.
///
/// He asked four questions of this card — «اين المسافة من والى واين سعر الكيلو
/// واين تفاصيل الطلب واين زر قبول ورفض؟» — so the render is the check: the
/// distance and the kilometre price, what the parcel is, and two buttons.
Shipment offer({
  double distanceKm = 8.4,
  String packageDescription = 'كتب وملفات',
  String dropAddress = '١٢ شارع السودان، فيصل',
  String recipientName = 'منى حسن',
}) =>
    Shipment(
      id: 'ship-offer-1',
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
      to: RidePlace(
        label: dropAddress,
        lat: 29.9580,
        lng: 31.2600,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-maadi',
      ),
      vehicleKey: 'bike',
      vehicleLabel: 'دراجة',
      paymentMethod: 'cash',
      paymentChannel: ShipmentPaymentChannel.cod,
      codAmount: 68,
      price: 68,
      distanceKm: distanceKm,
      packageDescription: packageDescription,
      recipientName: recipientName,
      recipientPhone: '01098765432',
      createdAt: DateTime(2026, 12, 25, 18, 40),
    );

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('the parcel card at 390 says the distance, the parcel, and both actions',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final ProviderContainer container =
        captainDrawerContainer(availableShipments: <Shipment>[offer()]);
    await tester.pumpWidget(captainDrawerApp(const CaptainShipRequestsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();

    // The two numbers he asked for: the road, and what a kilometre of it pays.
    expect(find.textContaining('المسافة 8.4 كم'), findsOneWidget);
    expect(find.textContaining('سعر الكيلو 8.1 ج'), findsOneWidget);
    // What he is carrying, and to whom — by name, never by number.
    expect(find.textContaining('كتب وملفات'), findsOneWidget);
    expect(find.textContaining('منى حسن'), findsOneWidget);
    expect(find.textContaining('01098765432'), findsNothing);
    expect(find.byType(OrderCallButton), findsOneWidget);
    // The money in the two halves he is handed: cash at the door, and what was
    // already paid to the platform.
    expect(find.textContaining('هتحصّله من العميل'), findsOneWidget);
    expect(find.textContaining('68 ج'), findsWidgets);
    // Both actions, not only accept.
    expect(find.byKey(const ValueKey<String>('ship-accept-ship-offer-1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ship-dismiss-ship-offer-1')), findsOneWidget);

    await expectLater(
      find.byType(CaptainShipRequestsScreen),
      matchesGoldenFile('baselines/captain_ship_card_390.png'),
    );
  });

  testWidgets('a parcel with no distance says so instead of inventing a rate',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final ProviderContainer container = captainDrawerContainer(
      availableShipments: <Shipment>[
        offer(distanceKm: 0, packageDescription: '', recipientName: ''),
      ],
    );
    await tester.pumpWidget(captainDrawerApp(const CaptainShipRequestsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('المسافة مش معروفة، فسعر الكيلو مش ظاهر'), findsOneWidget);
    expect(find.textContaining('وصف الشحنة مش متسجل'), findsOneWidget);
    expect(find.textContaining('اسم المستلم مش متسجل'), findsOneWidget);
  });
}
