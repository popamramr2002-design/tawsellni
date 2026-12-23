import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/presentation/ride_tracking_screen.dart';
import 'package:tawsellni/features/rides/presentation/widgets/ride_map.dart';

import 'support/ride_harness.dart';

/// Long-press handler: the SOS needs a two-second hold, so the test drives the
/// gesture itself instead of `longPress()`, which releases after 500 ms.
Future<void> _holdSos(WidgetTester tester) async {
  final Finder sos = find.byKey(const ValueKey<String>('tracking-sos'));
  final TestGesture gesture = await tester.startGesture(tester.getCenter(sos));
  // 500 ms until the long-press is recognised, then the two-second hold.
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(seconds: 2, milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the ride status, the captain card and five timeline steps',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(RideTrackingScreen.screenKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tracking-status')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tracking-captain-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tracking-timeline')), findsOneWidget);
    expect(find.text('كريم عبد التواب'), findsOneWidget);
    expect(find.text('هيونداي فيرنا • فضي • ف ي ر 233'), findsOneWidget);
  });

  testWidgets('draws the schematic map when tiles are switched off', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(RideMap.fallbackKey)), findsOneWidget);
  });

  testWidgets('keeps the PIN visible until the ride completes', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-pin')), findsOneWidget);
    expect(find.text('أعط هذا الرمز للكابتن قبل الانطلاق'), findsOneWidget);

    // The PIN stays visible while the captain is on the way so the rider can
    // still read it and hand it over.
    repository.advance(id);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('tracking-pin')), findsOneWidget);

    // It disappears once the ride is finished.
    repository.advance(id);
    repository.advance(id);
    repository.advance(id);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('tracking-pin')), findsNothing);
  });

  testWidgets('never shows a PIN for a ride nobody accepted yet',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository, accept: false);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-pin')), findsNothing);
    expect(find.byKey(const ValueKey<String>('tracking-captain-card')), findsNothing);
  });

  testWidgets('the SOS needs a two-second hold and then a confirmation',
      (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await _holdSos(tester);
    expect(find.text('تأكيد نداء الطوارئ'), findsOneWidget);

    await tester.tap(find.text('إرسال التنبيه'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-sos-sent')), findsOneWidget);
    expect(find.text('تم إرسال التنبيه'), findsOneWidget);
  });

  testWidgets('cancelling the SOS dialog sends nothing', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await _holdSos(tester);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('tracking-sos-sent')), findsNothing);
    expect(find.text('تم إرسال التنبيه'), findsNothing);
  });

  testWidgets('cancelling the ride marks it cancelled', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('tracking-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نعم، الإلغاء'));
    await tester.pumpAndSettle();

    expect(find.text('ملغية'), findsOneWidget);
    expect(repository.rideById(id)?.status.name, 'cancelled');
  });

  testWidgets('the chat button opens the ride chat', (WidgetTester tester) async {
    useTallScreen(tester);
    final DemoRideRepository repository = demoRideRepository();
    final String id = await seedDemoRide(repository);
    final ProviderContainer container = rideContainer(repository: repository);

    await tester.pumpWidget(rideRouterApp(RideTrackingScreen(rideId: id), container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('tracking-chat')));
    await tester.pumpAndSettle();

    expect(find.text('chat-marker-$id'), findsOneWidget);
  });

  testWidgets('an unknown ride id shows the empty state', (WidgetTester tester) async {
    useTallScreen(tester);
    final ProviderContainer container = rideContainer();

    await tester.pumpWidget(rideApp(const RideTrackingScreen(rideId: 'missing'), container));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد رحلة بهذا المعرّف'), findsOneWidget);
  });
}
