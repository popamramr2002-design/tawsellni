@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/presentation/route_preview_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/presentation/providers/order_providers.dart';

import 'golden_harness.dart';

/// The captain's detail screen, once per kind of work.
///
/// Assertions rather than a golden: this screen prints «منذ N دقيقة», which is
/// read from the wall clock, so a baseline would fail on its own overnight. The
/// render was captured by hand for the pictures; what guards the screen from
/// here on is what it says.
///
/// The card he photographed was a kitchen order wearing a ride's words: «مسار
/// الرحلة», «سعر الراكب», «بدون وجهة». These two renders are the check that the
/// type now decides what the screen says.
RideRequest kitchenOrder({bool withPin = false}) => RideRequest(
      id: 'req-kitchen',
      riderId: 'customer-1',
      serviceTypeId: 'intra',
      variant: 'kitchen',
      pickup: const GeoPoint(lat: 30.0173, lng: 31.2039, address: '١٢ شارع العشرين، فيصل'),
      dropoff: withPin
          ? const GeoPoint(lat: 30.0130, lng: 31.2000, address: '١٢ شارع السودان، فيصل')
          : const GeoPoint(lat: 0, lng: 0, address: '١٢ شارع السودان، فيصل'),
      distanceKm: 4.2,
      suggestedPrice: 15,
      riderPrice: 15,
      deliveryFee: 15,
      orderTotal: 223,
      paidAmount: 100,
      dueAmount: 123,
      itemsSummary: 'كشري وملوخية',
      status: RequestStatus.searching,
      createdAt: DateTime(2026, 12, 25, 18, 40),
    );

RideRequest rideRequest() => RideRequest(
      id: 'req-ride',
      riderId: 'customer-2',
      serviceTypeId: 'intra',
      pickup: const GeoPoint(lat: 30.0173, lng: 31.2039, address: 'شارع العشرين، فيصل'),
      dropoff: const GeoPoint(lat: 30.0600, lng: 31.2200, address: 'شارع الجيزة، المهندسين'),
      distanceKm: 9.4,
      suggestedPrice: 75,
      riderPrice: 75,
      serviceName: 'داخلي',
      status: RequestStatus.searching,
      createdAt: DateTime(2026, 12, 25, 18, 45),
    );

ProviderContainer _container(RideRequest request) => ProviderContainer(
      overrides: <Override>[
        requestByIdProvider(request.id).overrideWith((Ref ref) async => request),
      ],
    );

void main() {
  setUpAll(() async {
    // The map widget asks path_provider for a tile cache directory; there is no
    // plugin in a widget test, so it is answered with the temp dir.
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => Directory.systemTemp.path,
    );
    await loadGoldenFonts();
  });

  testWidgets('a kitchen order says it is a kitchen order, and the money is cash to collect',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final RideRequest request = kitchenOrder();
    await tester.pumpWidget(
      goldenApp(const RoutePreviewScreen(requestId: 'req-kitchen'), container: _container(request)),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(RoutePreviewScreen),
      matchesGoldenFile('baselines/captain_request_kitchen_390.png'),
    );

    expect(find.text('أوردر مطبخ'), findsOneWidget);
    expect(find.textContaining('اللي هتحمله: كشري وملوخية'), findsOneWidget);
    // The money at the door, and what was already paid — never one number
    // pretending to be the whole order.
    expect(find.textContaining('مدفوع أونلاين 100 ج.م من 223'), findsOneWidget);
    expect(find.textContaining('هتحصّل من العميل'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('request-money')), findsOneWidget);
    expect(find.text('مسار الرحلة'), findsNothing);
    expect(find.text('سعر الراكب'), findsNothing);
    // No pin behind the address: said out loud, not drawn as a destination.
    expect(find.byKey(const ValueKey<String>('request-no-pin-warning')), findsOneWidget);

  });

  testWidgets('a ride keeps the ride words', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 900);
    final RideRequest request = rideRequest();
    await tester.pumpWidget(
      goldenApp(const RoutePreviewScreen(requestId: 'req-ride'), container: _container(request)),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(RoutePreviewScreen),
      matchesGoldenFile('baselines/captain_request_ride_390.png'),
    );

    expect(find.text('مسار الرحلة'), findsOneWidget);
    expect(find.text('سعر الراكب'), findsOneWidget);
    expect(find.text('أوردر مطبخ'), findsNothing);
    expect(find.byKey(const ValueKey<String>('request-no-pin-warning')), findsNothing);

  });
}
