import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';

import 'support/ride_harness.dart';

/// Part I — «داخل المدينة» is its own screen: intra vehicles, a fixed badge and
/// a picker that cannot leave the city.
void main() {
  testWidgets('shows the intra badge and forces the intra tier',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    // A cross-governorate drop-off would be `travel` on the shared screen; the
    // intra product must still price and badge as inside the city.
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(dokki());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.intra), container),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('ride-mode-intra')), findsOneWidget);
    expect(find.text('داخل المدينة'), findsWidgets);
    // The tier badge lives on the vehicle step now.
    await advanceBookingStep(tester);
    expect(
      find.byKey(ValueKey<String>('tier-badge-${RideTier.intra.label}')),
      findsOneWidget,
    );
    expect(find.text('بين المحافظات'), findsNothing);
  });

  testWidgets('offers only the intra vehicles', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(nasrCity());

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.intra), container),
    );
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-private')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-scooter')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-tricycle')), findsOneWidget);
    // The panel's «داخل المدينة» rows include فان and the two trucks; أتوبيس is
    // not in that zone, so it is the one that must not appear.
    expect(find.byKey(const ValueKey<String>('ride-vehicle-van')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-bus')), findsNothing);
  });

  testWidgets('the destination picker pins one point on the map',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());

    await tester.pumpWidget(
      rideApp(const RideBookingScreen(mode: RideMode.intra), container),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('ride-to-field')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
    // Neither a governorate step nor an area list: the rider pins the drop-off.
    expect(find.byKey(const ValueKey<String>('picker-governorate')), findsNothing);
  });
}
