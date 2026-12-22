import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/settings/app_settings.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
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

  testWidgets('with the flags off «ابدأ التوصيلة» advances without any PIN',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpTrip(tester, container);

    await tester.tap(find.text('ابدأ التوصيلة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(demoStoreTrip(pinnedTripId)!.status, TripStatus.started);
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
    for (int i = 0; i < 4; i++) {
      await tester.enterText(find.byKey(ValueKey<String>('pin-digit-$i')), '9');
    }
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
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
    for (int i = 0; i < 4; i++) {
      await tester.enterText(find.byKey(ValueKey<String>('pin-digit-$i')), '1234'[i]);
    }
    await tester.tap(find.byKey(const ValueKey<String>('pin-verify')));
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
