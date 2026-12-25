import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/settings/app_settings.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/auth/presentation/widgets/otp_input.dart';
import 'package:tawsellni/features/captain/presentation/active_trip_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

import 'support/captain_harness.dart';

Future<void> pumpTrip(
  WidgetTester tester,
  ProviderContainer container, {
  String tripId = pinnedTripId,
}) async {
  useTallCaptainScreen(tester, height: 2400);
  await tester.pumpWidget(captainRouterApp(ActiveTripScreen(tripId: tripId), container));
  await tester.pump();
  await tester.pump();
}

Future<void> enterCode(WidgetTester tester, String code) async {
  await tester.enterText(
    find.descendant(of: find.byType(OtpInput), matching: find.byType(TextField)),
    code,
  );
  await tester.pump();
}

Future<void> disposeTrip(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUp(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainTripEnabled(false);
    FeatureFlags.setCaptainPinEnabled(false);
    seedDemoTrip();
  });

  tearDown(() {
    CaptainRepository.resetDemoPinState();
    FeatureFlags.setCaptainTripEnabled(false);
    FeatureFlags.setCaptainPinEnabled(false);
  });

  testWidgets('with the flags off the trip screen is the pre-Step-10 screen',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    expect(find.text('الرحلة الجارية'), findsOneWidget);
    expect(find.text('ابدأ التوصيلة'), findsOneWidget);
    expect(find.text('تفاصيل الأرباح'), findsNothing);
    await disposeTrip(tester);
  });

  testWidgets('with the flags off the start is still gated by the rider code',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    // The flags no longer decide this. The action reads the ride row, so the
    // sheet opens and the trip waits for the four digits even here — the build
    // that started a live ride on a tap was one where this answered `true`
    // without asking anybody.
    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('pin-verify')), findsOneWidget);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);

    await enterCode(tester, '1234');
    await tester.pumpAndSettle();

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
    await disposeTrip(tester);
  });

  testWidgets('the ride screen is not live under the sheet',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pumpAndSettle();

    // The sheet is on top, and the screen it covers is out of the tap path: the
    // route is offstage, the body absorbs pointers, and the action itself is
    // switched off. A tap that lands on the screen underneath is a start nobody
    // confirmed.
    final Finder bodyFinder = find.byKey(
      const ValueKey<String>('active-trip-body'),
      skipOffstage: false,
    );
    expect(tester.widget<AbsorbPointer>(bodyFinder).absorbing, isTrue);
    final Finder actionFinder = find.byKey(
      const ValueKey<String>('active-trip-action'),
      skipOffstage: false,
    );
    expect(tester.widget<FilledButton>(actionFinder).onPressed, isNull);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);

    // Backing out of the sheet leaves the screen usable again, and the trip
    // where it was.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(actionFinder).onPressed, isNotNull);
    expect(tester.widget<AbsorbPointer>(bodyFinder).absorbing, isFalse);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    await disposeTrip(tester);
  });

  testWidgets('with both flags on the same tap opens the PIN screen',
      (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    FeatureFlags.setCaptainPinEnabled(true);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pumpAndSettle();

    expect(find.text('رمز الرحلة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pin-verify')), findsOneWidget);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    await disposeTrip(tester);
  });

  testWidgets('a wrong PIN leaves the trip where it was', (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    FeatureFlags.setCaptainPinEnabled(true);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pumpAndSettle();
    await enterCode(tester, '9999');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('باقي 2 محاولة'), findsOneWidget);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.arrived);
    await disposeTrip(tester);
  });

  testWidgets('the correct PIN starts the trip and returns to it',
      (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    FeatureFlags.setCaptainPinEnabled(true);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pumpAndSettle();
    await enterCode(tester, '1234');
    await tester.pumpAndSettle();

    expect(find.text('الرحلة الجارية'), findsOneWidget);
    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
    await disposeTrip(tester);
  });

  testWidgets('a started trip shows the fare and commission summary',
      (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    seedDemoTrip(status: TripStatus.started);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    expect(find.text('تفاصيل الأرباح'), findsOneWidget);
    expect(find.text('صافي أرباحك'), findsOneWidget);
    expect(find.textContaining('عمولة المنصة'), findsOneWidget);
    await disposeTrip(tester);
  });

  testWidgets('the commission follows the level discount', (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    seedDemoTrip(status: TripStatus.started, price: 200);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    // Demo captain is gold: base rate minus 8 points.
    const double expectedRate = AppSettings.fallbackCommissionRides - 8;
    expect(find.textContaining('عمولة المنصة (${expectedRate.toStringAsFixed(0)}%)'), findsOneWidget);
    await disposeTrip(tester);
  });

  testWidgets('an unknown trip shows the empty state', (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container, tripId: 't-does-not-exist');

    expect(find.text('الرحلة غير متاحة'), findsOneWidget);
    await disposeTrip(tester);
  });

  testWidgets('the pre-trip screen still offers «لقد وصلت»', (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    seedDemoTrip(status: TripStatus.arriving);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    expect(find.text('لقد وصلت'), findsOneWidget);
    await disposeTrip(tester);
  });

  testWidgets('a cancelled deep link never shows the commission card',
      (WidgetTester tester) async {
    FeatureFlags.setCaptainTripEnabled(true);
    seedDemoTrip(status: TripStatus.cancelled);
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    expect(find.text('تفاصيل الأرباح'), findsNothing);
    await disposeTrip(tester);
  });
}
