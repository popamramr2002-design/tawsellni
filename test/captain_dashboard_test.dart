import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';

import 'support/captain_harness.dart';

Future<void> pumpDashboard(WidgetTester tester, ProviderContainer container) async {
  useTallCaptainScreen(tester, height: 2400);
  await tester.pumpWidget(captainRouterApp(const CaptainDashboardScreen(), container));
  await tester.pump();
  await tester.pumpAndSettle();
}

Future<void> disposeDashboard(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUp(() {
    DemoStore.instance.setActive(false);
  });

  testWidgets('renders the availability bar and the orders, and nothing else',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(find.byKey(const ValueKey<String>(CaptainDashboardScreen.screenKey)), findsOneWidget);
    // The name and the vehicle live in the drawer now; the dashboard opens on
    // the control he came for.
    expect(find.text('كريم عبد التواب'), findsNothing);
    expect(find.byKey(const ValueKey<String>('dashboard-availability')), findsOneWidget);
    // The earnings card lives in the drawer now, and the shortcuts row is gone:
    // the middle of the screen holds orders and nothing else.
    expect(find.byKey(const ValueKey<String>('dashboard-earnings')), findsNothing);
    expect(find.byKey(const ValueKey<String>('dashboard-stats')), findsNothing);
    expect(find.text('أرباح الشهر'), findsNothing);
    expect(find.text('اختصارات'), findsNothing);
    await disposeDashboard(tester);
  });

  testWidgets('starts offline and says so instead of faking requests',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('dashboard-availability-state'))).data,
      'غير متاح',
    );
    // One message, and it names the reason rather than pointing at a control.
    expect(find.textContaining('فعّل الاستقبال'), findsNothing);
    expect(find.textContaining('الاستقبال'), findsNothing);
    expect(find.text('أنت غير متاح'), findsNothing);
    await disposeDashboard(tester);
  });

  testWidgets('turning the switch on calls the repository once',
      (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-toggle')));
    await tester.pumpAndSettle();

    expect(repository.availabilityCalls, <bool>[true]);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('dashboard-availability-state'))).data,
      'متاح',
    );
    await disposeDashboard(tester);
  });

  testWidgets('a failing availability change keeps the switch off',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(failAvailability: true),
    );
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-toggle')));
    await tester.pumpAndSettle();

    // The refusal is said once, in the card, and the state stays offline.
    expect(find.byKey(const ValueKey<String>('dashboard-availability-reason')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('dashboard-availability-state'))).data,
      'غير متاح',
    );
    await disposeDashboard(tester);
  });

  testWidgets('an active captain sees the incoming request cards',
      (WidgetTester tester) async {
    DemoStore.instance.setActive(true);
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('dashboard-availability-state'))).data,
      'متاح',
    );
    expect(find.byKey(const ValueKey<String>('dashboard-request-r-nearby-1')), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('an active captain with no requests sees the empty state',
      (WidgetTester tester) async {
    DemoStore.instance.setActive(true);
    final ProviderContainer container = captainContainer(
      captain: _NoRequestsRepository(),
    );
    await pumpDashboard(tester, container);

    expect(find.text('لا توجد طلبات الآن'), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('a failing feed shows the error and a retry',
      (WidgetTester tester) async {
    DemoStore.instance.setActive(true);
    final ProviderContainer container = captainContainer(
      captain: RecordingCaptainRepository(failNearby: true),
    );
    await pumpDashboard(tester, container);

    expect(find.textContaining('تعذّر تحميل الطلبات'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await disposeDashboard(tester);
  });

  test('the poll interval is the documented fifteen seconds', () {
    expect(CaptainDashboardScreen.pollInterval, const Duration(seconds: 15));
  });
}

class _NoRequestsRepository extends RecordingCaptainRepository {
  @override
  Future<List<RideRequest>> nearbyRequests({Map<String, Set<String>>? serviceVehicles}) async =>
      const <RideRequest>[];
}
