import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/auth/presentation/widgets/otp_input.dart';
import 'package:tawsellni/features/captain/presentation/active_trip_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_harness.dart';

/// «تم التسليم» is the one button that closes a ride, and since 22 December it
/// was refused by the database at every press: no proof photo, then no verified
/// rider code. This walks the whole path the way the captain does.
Future<void> pumpStartedTrip(WidgetTester tester, ProviderContainer container) async {
  useTallCaptainScreen(tester, height: 2600);
  await tester.pumpWidget(captainRouterApp(const ActiveTripScreen(tripId: pinnedTripId), container));
  await tester.pump();
  await tester.pump();
}

Future<void> enterCode(WidgetTester tester, String digits) async {
  await tester.enterText(
    find.descendant(of: find.byType(OtpInput), matching: find.byType(TextField)),
    digits,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainTripEnabled(false);
    FeatureFlags.setCaptainPinEnabled(false);
    seedDemoTrip(status: TripStatus.started);
  });

  tearDown(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainTripEnabled(false);
    FeatureFlags.setCaptainPinEnabled(false);
  });

  testWidgets('«تم التسليم» asks for the delivery code, not the ride PIN',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStartedTrip(tester, container);

    await tester.tap(find.text('انتهاء الرحله'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم'));
    await tester.pumpAndSettle();

    expect(find.text('رمز التسليم'), findsOneWidget);
    expect(find.text('اسأل الراكب عن رمز التسليم'), findsOneWidget);
    // Nothing has closed yet: the code is the last gate.
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a wrong code says so and leaves the ride open', (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStartedTrip(tester, container);

    await tester.tap(find.text('انتهاء الرحله'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم'));
    await tester.pumpAndSettle();

    await enterCode(tester, '9999');

    expect(find.textContaining('باقي 2 محاولة'), findsOneWidget);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('the right code closes the ride and takes the captain to the wallet',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpStartedTrip(tester, container);

    await tester.tap(find.text('انتهاء الرحله'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم'));
    await tester.pumpAndSettle();

    await enterCode(tester, CaptainRepository.demoDeliveryCode);
    await tester.pumpAndSettle();

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.completed);
    // The captain rates the rider before the wallet now: `rate_trip` is the
    // only place a captain_rating comes from, so the flow leads there.
    expect(find.textContaining('rate-marker-'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
