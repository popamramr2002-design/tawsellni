import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/presentation/ride_tracking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';

import 'support/ride_harness.dart';

/// The rider's half of the delivery gate: the four digits she reads out at the
/// door. Before this card existed the app never showed them, while the push
/// notification said «كود التسليم ظهر في شاشة التتبع».
ProviderContainer containerWithDeliveryCode(
  DemoRideRepository repository,
  String? code,
) {
  FeatureFlags.setRealtimeEnabled(true);
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      rideRepositoryProvider.overrideWithValue(repository),
      mapTilesEnabledProvider.overrideWithValue(false),
      surgeRateProvider.overrideWithValue(0),
      riderDeliveryCodeProvider.overrideWith((Ref ref, String rideId) async => code),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

const String deliveryCode = '2468';

void main() {
  testWidgets('the rider sees the delivery code while a captain is on the ride',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = containerWithDeliveryCode(repository, deliveryCode);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsOneWidget);
    expect(find.text('رمز التسليم'), findsOneWidget);
    expect(find.text('أعطه للكابتن عند الوصول'), findsOneWidget);
    for (int i = 0; i < deliveryCode.length; i++) {
      expect(find.text(deliveryCode[i]), findsWidgets);
    }
  });

  testWidgets('no code, no card: the tracking screen is left as it was',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = containerWithDeliveryCode(repository, null);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsNothing);
    expect(find.byKey(const ValueKey<String>('tracking-status')), findsOneWidget);
  });

  testWidgets('the card is gone once the ride closes', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = containerWithDeliveryCode(repository, deliveryCode);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsOneWidget);

    for (int step = 0; step < 4; step++) {
      repository.advance(id);
    }
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsNothing);
  });

  testWidgets('the card is not shown before a captain accepts', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, accept: false);
    final ProviderContainer container = containerWithDeliveryCode(repository, deliveryCode);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsNothing);
  });

  testWidgets('the pickup code and the delivery code are two cards, in that order',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = containerWithDeliveryCode(repository, deliveryCode);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-pin')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tracking-delivery-code')), findsOneWidget);
    // Two four-digit codes on one screen must not look like the same card. The
    // words differ, and the pickup code comes first: it is the one the captain
    // asks for at the door, and the delivery code is the one he asks for at the
    // end of the trip.
    expect(find.text('رمز الرحلة'), findsOneWidget);
    expect(find.text('رمز التسليم'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey<String>('tracking-pin'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey<String>('tracking-delivery-code'))).dy),
    );
  });
}
