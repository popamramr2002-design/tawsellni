import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/features/rider_orders/data/vehicle_options.dart';

import 'support/ride_harness.dart';

void main() {
  tearDown(() => VehicleOptionsSettings.debugReset());

  testWidgets(
    'hiding a vehicle on the service page removes it from the booking screen',
    (WidgetTester tester) async {
      useTallScreen(tester);
      // Mirrors the write performed by the service workspace: the scope flag
      // and its ride: mirror are both switched off, so the booking screen
      // (which reads the same keys) drops the vehicle.
      VehicleOptionsSettings.debugOverride(
        options: const <String, VehicleOption>{
          'inside_city:موتوسيكل': VehicleOption(visible: false, hourlyRate: 60),
          'intercity:موتوسيكل': VehicleOption(visible: false, hourlyRate: 0),
          'ride:scooter': VehicleOption(visible: false, hourlyRate: 60),
          'inside_city:ملاكي': VehicleOption(visible: true, hourlyRate: 0),
        },
      );

      final ProviderContainer container = rideContainer();
      container.read(rideBookingProvider.notifier).setFrom(maadi());
      container.read(rideBookingProvider.notifier).setTo(nasrCity());

      await tester.pumpWidget(
        rideApp(const RideBookingScreen(mode: RideMode.intra), container),
      );
      await tester.pumpAndSettle();
      await advanceBookingStep(tester);

      expect(
        find.byKey(const ValueKey<String>('ride-vehicle-scooter')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('ride-vehicle-private')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'hiding the ride service on the service page removes every booking vehicle',
    (WidgetTester tester) async {
      useTallScreen(tester);
      VehicleOptionsSettings.debugOverride(
        activeServiceCodes: const <String>{'ship'},
      );

      final ProviderContainer container = rideContainer();
      container.read(rideBookingProvider.notifier).setFrom(maadi());
      container.read(rideBookingProvider.notifier).setTo(nasrCity());

      await tester.pumpWidget(
        rideApp(const RideBookingScreen(mode: RideMode.intra), container),
      );
      await tester.pumpAndSettle();
      await advanceBookingStep(tester);

      expect(
        find.byKey(const ValueKey<String>('ride-vehicle-scooter')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('ride-vehicle-private')),
        findsNothing,
      );
    },
  );
}