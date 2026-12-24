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

  testWidgets('renders the identity, availability, earnings and shortcuts',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(find.byKey(const ValueKey<String>(CaptainDashboardScreen.screenKey)), findsOneWidget);
    expect(find.text('كريم عبد التواب'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dashboard-availability')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dashboard-earnings')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dashboard-stats')), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('starts offline and says so instead of faking requests',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(find.text('غير متاح'), findsOneWidget);
    expect(find.text('أنت غير متاح'), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('turning the switch on calls the repository once',
      (WidgetTester tester) async {
    final RecordingCaptainRepository repository = RecordingCaptainRepository();
    final ProviderContainer container = captainContainer(captain: repository);
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-toggle')));
    await tester.pumpAndSettle();

    expect(repository.availability, <bool>[true]);
    expect(find.textContaining('أنت متاح الآن'), findsOneWidget);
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

    expect(find.textContaining('تعذّر تحديث حالة الاستقبال'), findsOneWidget);
    final Switch toggle = tester.widget<Switch>(
      find.byKey(const ValueKey<String>('dashboard-toggle')),
    );
    expect(toggle.value, isFalse);
    await disposeDashboard(tester);
  });

  testWidgets('an active captain sees the incoming request cards',
      (WidgetTester tester) async {
    DemoStore.instance.setActive(true);
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    expect(find.text('متاح للطلبات'), findsOneWidget);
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

  testWidgets('the statistics shortcut opens the stats route',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-stats')));
    await tester.pumpAndSettle();

    expect(find.text('stats-marker'), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('the vehicle shortcut opens the vehicle route',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-vehicle')));
    await tester.pumpAndSettle();

    expect(find.text('vehicle-marker'), findsOneWidget);
    await disposeDashboard(tester);
  });

  testWidgets('the withdrawal shortcut opens the withdrawal route',
      (WidgetTester tester) async {
    final ProviderContainer container = captainContainer();
    await pumpDashboard(tester, container);

    await tester.tap(find.byKey(const ValueKey<String>('dashboard-withdraw')));
    await tester.pumpAndSettle();

    expect(find.text('withdraw-marker'), findsOneWidget);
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
