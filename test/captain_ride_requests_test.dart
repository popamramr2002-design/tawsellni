import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ride_requests_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

RideRequest request(String id, {RequestStatus status = RequestStatus.searching}) => RideRequest(
      id: id,
      riderId: 'rider-1',
      serviceTypeId: 'intra',
      pickup: const GeoPoint(lat: 30.01, lng: 31.20, address: 'المعادي، القاهرة'),
      dropoff: const GeoPoint(lat: 30.05, lng: 31.24, address: 'مدينة نصر، القاهرة'),
      distanceKm: 8.4,
      durationMin: 24,
      suggestedPrice: 60,
      riderPrice: 65,
      status: status,
      createdAt: DateTime(2026, 1, 1),
    );

/// Part J (J2.3) — ride requests only, in three buckets.
void main() {
  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2000);
    await tester.pumpWidget(captainDrawerApp(const CaptainRideRequestsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('a pending request opens its detail on accept', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(pending: <RideRequest>[request('r-1')]);
    await pump(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-ride-request-r-1')), findsOneWidget);
    expect(find.text('المعادي، القاهرة'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-ride-accept-r-1')));
    await tester.pumpAndSettle();

    expect(find.text('marker-request-r-1'), findsOneWidget);
  });

  testWidgets('rejecting hides the card without touching the server',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(pending: <RideRequest>[request('r-2')]);
    await pump(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('captain-ride-reject-r-2')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('captain-ride-request-r-2')), findsNothing);
    expect(find.text(testL10n.t('captain_requests_empty')), findsOneWidget);
  });

  testWidgets('the filters switch between pending, assigned and in progress',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      pending: <RideRequest>[request('r-3')],
      scheduled: <RideRequest>[request('r-4')],
      activeTrip: const Trip(
        id: 't-1',
        requestId: 'r-5',
        captainId: 'c-1',
        status: TripStatus.arrived,
        finalPrice: 90,
        distanceKm: 6.5,
        dropAddress: 'التجمع الخامس',
      ),
    );
    await pump(tester, container);
    expect(find.byKey(const ValueKey<String>('captain-ride-request-r-3')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-ride-filter-assigned')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('captain-ride-request-r-4')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-ride-request-r-3')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('captain-ride-filter-in_progress')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('captain-ride-in-progress')), findsOneWidget);
  });
}
