import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';

import 'support/ride_harness.dart';

/// Part I — «خارج المدينة» offers the inter and travel fleet and keeps the
/// automatic tier badge, because the trip itself decides between the two.
void main() {
  testWidgets('shows the inter badge', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(nasrCity());

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.inter), container),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ride-mode-inter')), findsOneWidget);
    expect(find.text('خارج المدينة'), findsWidgets);
    // The tier badge lives on the vehicle step now.
    await advanceBookingStep(tester);
    expect(find.text('بين الأحياء'), findsWidgets);
  });

  testWidgets('offers the inter and travel vehicles together',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(dokki());

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.inter), container),
    );
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-private')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-van')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-bus')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-scooter')), findsNothing);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-tricycle')), findsNothing);
  });

  testWidgets('the destination picker opens the map sheet',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.inter), container),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('ride-to-field')));
    await tester.pumpAndSettle();

    // One pin on the map: the picker has no governorate list any more.
    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
  });
}
