import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/domain/ride_vehicles.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';

import 'support/ride_harness.dart';
import 'support/payment_picker.dart';

/// Fails the create call so the screen's error path can be asserted.
class _FailingRepository extends DemoRideRepository {
  _FailingRepository() : super(autoAdvance: false);

  @override
  Future<Ride> requestRide(RideBookingDraft draft) async =>
      throw StateError('لا يوجد اتصال');
}

bool _ctaEnabled(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byKey(const ValueKey<String>('ride-cta'))).enabled;

void _pickRoute(ProviderContainer container, {required String to}) {
  container.read(rideBookingProvider.notifier).setFrom(maadi());
  container
      .read(rideBookingProvider.notifier)
      .setTo(to == 'nasr' ? nasrCity() : to == 'dokki' ? dokki() : maadi(label: 'المعادي'));
  container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
}

void main() {
  testWidgets('renders the booking scaffold with a disabled CTA', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(RideBookingScreen.screenKey)), findsOneWidget);
    expect(find.text('توصيل'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('ride-from-field')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-to-field')), findsOneWidget);
    expect(_ctaEnabled(tester), isFalse);
    expect(find.byKey(const ValueKey<String>('ride-cta-hint')), findsOneWidget);
  });

  testWidgets('keeps the CTA disabled when only the pickup is known', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    expect(find.text('المعادي، القاهرة'), findsWidgets);
    expect(find.textContaining('اختر الوجهة'), findsWidgets);
    expect(_ctaEnabled(tester), isFalse);
  });

  testWidgets('with only the destination set the reason names the pickup', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setTo(maadi());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    // The destination is filled, so naming it would send the rider back to the
    // one field that is already done. The reason names the pickup instead.
    expect(_ctaEnabled(tester), isFalse);
    expect(find.textContaining('اختر نقطة الانطلاق'), findsWidgets);
    expect(find.textContaining('اختر الوجهة أولًا'), findsNothing);
  });

  testWidgets('shows the intra tier badge for a trip inside one neighbourhood',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    _pickRoute(container, to: 'maadi');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    expect(
      find.byKey(ValueKey<String>('tier-badge-${RideTier.intra.label}')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('ride-eta')), findsOneWidget);
  });

  testWidgets('lists exactly the vehicles the intra tier allows', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    _pickRoute(container, to: 'maadi');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    // The cards are the panel's rows for «داخل المدينة», in the admin's order.
    expect(find.byKey(const ValueKey<String>('ride-vehicle-private')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-scooter')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-tricycle')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-quarter_ton')), findsOneWidget);
    // The panel calls it «تروسيكل»; the app used to print its own «توك توك».
    expect(find.text('تروسيكل'), findsWidgets);
    expect(find.textContaining('توك توك'), findsNothing);
    // A class the panel did not put in this zone is not offered.
    expect(find.byKey(const ValueKey<String>('ride-vehicle-bus')), findsNothing);
  });

  testWidgets('a class the panel has not priced says so on its card',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer(
      insideCityOffers: <ServiceVehicleType>[
        panelOffer('tricycle', 'تروسيكل', order: 1),
        panelOffer('private', 'ملاكي', base: 12, perKm: 6.5, order: 2),
      ],
    );
    _pickRoute(container, to: 'maadi');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();
    await advanceBookingStep(tester);

    // The row exists, so the class is offered — but it has no fare of its own,
    // and borrowing the zone's number is what made every class cost the same.
    expect(find.byKey(const ValueKey<String>('ride-vehicle-tricycle')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('ride-vehicle-unpriced-tricycle')),
      findsOneWidget,
    );
    expect(container.read(bookingModeVehiclesProvider(RideMode.intra))
        .firstWhere((RideVehicle v) => v.key == 'tricycle').fareKnown, isFalse);
    expect(container.read(bookingModeVehiclesProvider(RideMode.intra))
        .firstWhere((RideVehicle v) => v.key == 'private').fareKnown, isTrue);
  });

  testWidgets('a travel tier swaps the vehicle list for van and bus', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    _pickRoute(container, to: 'dokki');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    // «خارج المدينة» is its own list: the panel's rows for that zone, which are
    // the long-distance fleet. «داخل المدينة» keeps the city six, so a class in
    // one zone and not the other never leaks across.
    expect(find.text('خارج المدينة'), findsWidgets);
    expect(
      container
          .read(bookingModeVehiclesProvider(RideMode.inter))
          .map((RideVehicle v) => v.key)
          .toList(),
      <String>['private', 'van', 'bus'],
    );
    expect(
      container
          .read(bookingModeVehiclesProvider(RideMode.intra))
          .map((RideVehicle v) => v.key),
      isNot(contains('bus')),
    );
    await advanceBookingStep(tester);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-van')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-vehicle-scooter')), findsOneWidget);
  });

  testWidgets('the price card shows the tier multiplier and the total',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer(
      extraOverrides: <Override>[
        // No answer from the server, so the card falls back to the device's
        // own breakdown — the path this test is about.
        serverFareProvider.overrideWith((Ref ref, RideMode mode) async => null),
      ],
    );
    _pickRoute(container, to: 'nasr');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    expect(find.byKey(const ValueKey<String>('ride-price-card')), findsOneWidget);
    expect(find.text('معامل نطاق الرحلة ×1.4'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ride-total')), findsOneWidget);
  });

  testWidgets('the price card shows the server fare alone when it answers',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer(
      extraOverrides: <Override>[
        serverFareProvider.overrideWith((Ref ref, RideMode mode) async => 77.5),
      ],
    );
    _pickRoute(container, to: 'nasr');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    expect(find.byKey(const ValueKey<String>('ride-price-card')), findsOneWidget);
    // The number charged is the server's, so the device's breakdown — which no
    // longer adds up to it — is not on the card at all.
    expect(find.text('معامل نطاق الرحلة ×1.4'), findsNothing);
    expect(find.byKey(const ValueKey<String>('ride-total')), findsOneWidget);
  });

  testWidgets('the CTA is ready with cash preselected',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(nasrCity());
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    // Cash ships as the preselected method (19cb799), so a route is enough.
    expect(container.read(rideBookingProvider).paymentMethod, 'cash');
    expect(_ctaEnabled(tester), isTrue);

    await advanceBookingStep(tester);
    await pickPaymentMethod(tester, 'wallet');

    expect(container.read(rideBookingProvider).paymentMethod, 'wallet');
    expect(_ctaEnabled(tester), isTrue);
  });

  testWidgets('selecting another vehicle changes the total', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    _pickRoute(container, to: 'maadi');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    // Step 1 → step 2, read the total, go back, change the vehicle, read again.
    await advanceBookingStep(tester, times: 2);
    final String before = tester
        .widget<Text>(find.byKey(const ValueKey<String>('ride-summary-total')))
        .data!;

    await tester.tap(find.byKey(const ValueKey<String>('ride-step-back')));
    await tester.pumpAndSettle();

    final Finder tricycle = find.byKey(const ValueKey<String>('ride-vehicle-tricycle'));
    await tester.ensureVisible(tricycle);
    await tester.pumpAndSettle();
    await tester.tap(tricycle);
    await tester.pumpAndSettle();

    await advanceBookingStep(tester);
    final String after = tester
        .widget<Text>(find.byKey(const ValueKey<String>('ride-summary-total')))
        .data!;

    expect(before, isNot(after));
    expect(container.read(rideBookingProvider).vehicleKey, 'tricycle');
  });

  testWidgets('tapping the destination field opens the location picker',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('ride-to-field')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('location-picker-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('picker-map')), findsOneWidget);
  });

  testWidgets('creating the ride navigates to its tracking screen', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    _pickRoute(container, to: 'nasr');
    await tester.pumpWidget(rideRouterApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester, times: 3);

    expect(find.textContaining('tracking-marker-'), findsOneWidget);
    expect(container.read(rideBookingProvider).hasRoute, isFalse);
  });

  testWidgets('a failing repository shows the error snackbar', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer(repository: _FailingRepository());
    _pickRoute(container, to: 'nasr');
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    await advanceBookingStep(tester, times: 3);

    expect(find.byKey(const ValueKey<String>('ride-booking-error')), findsOneWidget);
    expect(find.textContaining('تعذّر إنشاء الطلب'), findsOneWidget);
  });

  testWidgets('the safety switches moved to the settings screen', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();
    await tester.pumpWidget(rideApp(const RideBookingScreen(), container));
    await tester.pumpAndSettle();

    // The eleven switches are no longer inline: the form keeps one row that
    // opens `/settings/safety` (also reachable from the profile menu).
    expect(find.byKey(const ValueKey<String>('safety-panel')), findsNothing);
    expect(find.byKey(const ValueKey<String>('ride-safety-btn')), findsOneWidget);
  });
}
