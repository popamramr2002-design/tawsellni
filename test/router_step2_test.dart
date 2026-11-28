import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/router/shells.dart';
import 'package:tawsellni/core/router/step2_routes.dart';
import 'package:tawsellni/features/_placeholders/placeholder_screen.dart';

/// Phase A — Step 2: every new route opens, every shell has four tabs, and the
/// `use_new_shells` flag picks between the old and the new shells.
void main() {
  setUp(() {
    FeatureFlags.setSafetyPanelEnabled(false);
    FeatureFlags.setRideBookingEnabled(false);
    FeatureFlags.setRideTrackingEnabled(false);
    FeatureFlags.setRideChatEnabled(false);
    FeatureFlags.setRideRatingEnabled(false);
    FeatureFlags.setShipBookingEnabled(false);
    FeatureFlags.setShipTrackingEnabled(false);
    FeatureFlags.setGroceryEnabled(false);
    FeatureFlags.setGroceryTrackingEnabled(false);
    FeatureFlags.setSchoolParentEnabled(false);
    FeatureFlags.setSchoolTrackingEnabled(false);
    FeatureFlags.setSchoolCaptainEnabled(false);
    FeatureFlags.setCaptainPinEnabled(false);
    FeatureFlags.setCaptainTripEnabled(false);
    FeatureFlags.setCaptainVehicleEnabled(false);
    FeatureFlags.setCaptainStatsEnabled(false);
    FeatureFlags.setCaptainWithdrawEnabled(false);
    FeatureFlags.setCaptainDashboardEnabled(false);
  });
  group('المسارات الجديدة تُفتح دون crash', () {
    const List<String> paths = <String>[
      '/ride/intra',
      '/ride/inter',
      '/ride/tracking/r1',
      '/ride/chat/r1',
      '/ride/rating/r1',
      '/ship',
      '/ship/tracking/s1',
      '/grocery',
      '/grocery/product/p1',
      '/cart',
      '/checkout',
      '/school/add-student',
      '/school/tracking/st1',
      '/school/invoices',
      '/parent/dashboard',
      '/parent/student/st1',
      '/parent/absence/st1',
      '/coupons',
      '/captain/pin/t1',
      '/captain/school-trip/t1',
      '/captain/vehicle',
      '/captain/stats',
      '/captain/withdraw',
    ];

    for (final String path in paths) {
      testWidgets('.$path', (WidgetTester tester) async {
        final GoRouter router = GoRouter(
          initialLocation: path,
          routes: step2PlaceholderRoutes(),
        );
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(PlaceholderScreen), findsOneWidget);
      });
    }

    testWidgets('تمرير args عبر extra يصل للشاشة', (WidgetTester tester) async {
      final GoRouter router = GoRouter(
        initialLocation: AppRoutes.ride,
        routes: step2PlaceholderRoutes(),
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.go(AppRoutes.rideTracking('trip-42'),
          extra: const RideRouteArgs(id: 'trip-42'));
      await tester.pumpAndSettle();

      expect(find.byType(PlaceholderScreen), findsOneWidget);
      expect(find.text('المعرّف: trip-42'), findsOneWidget);
    });
  });

  group('الشِلّات الجديدة', () {
    // Part J removed the Rider and Captain four-tab shells with their bottom
    // bar; only the Parent and Admin placeholders still carry one.
    test('طول التبويبات 3 / 4', () {
      expect(ParentShell.tabs.length, 3);
      expect(AdminShell.tabs.length, 4);
    });

    testWidgets('الشِل يرسم 4 تبويبات بمعرّفات ثابتة', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: AppNavigationBar(
              tabs: AdminShell.tabs,
              currentIndex: 0,
              onSelected: (_) {},
              prefix: 'admin4',
            ),
          ),
        ),
      );

      expect(find.byType(NavigationDestination), findsNWidgets(4));
      expect(find.byKey(const ValueKey<String>('admin4-tab-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('admin4-tab-3')), findsOneWidget);
      expect(find.text('المستخدمون'), findsOneWidget);
    });

    testWidgets('NavigationBar material 3 للشِلّين المتبقيين', (WidgetTester tester) async {
      final List<List<ShellTab>> all = <List<ShellTab>>[
        ParentShell.tabs,
        AdminShell.tabs,
      ];
      for (int i = 0; i < all.length; i++) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: AppNavigationBar(
                tabs: all[i],
                currentIndex: 0,
                onSelected: (_) {},
                prefix: 'shell$i',
              ),
            ),
          ),
        );
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationDestination), findsNWidgets(all[i].length));
      }
    });
  });

  group('feature flag use_new_shells', () {
    tearDown(() => FeatureFlags.setUseNewShells(false));

    test('false = الشِل القديم ولا redirect', () {
      FeatureFlags.setUseNewShells(false);

      expect(FeatureFlags.landingLocation(captain: false), AppRoutes.home);
      expect(FeatureFlags.landingLocation(captain: true), AppRoutes.captainHome);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.home, captain: false), isNull);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.captainHome, captain: true), isNull);
    });

    test('true = الشِل الجديد والتحويل للمسار الجديد', () {
      FeatureFlags.setUseNewShells(true);

      expect(FeatureFlags.landingLocation(captain: false), AppRoutes.riderShellHome);
      expect(FeatureFlags.landingLocation(captain: true), AppRoutes.captainShellDashboard);

      expect(FeatureFlags.shellRedirectFor(AppRoutes.home, captain: false), AppRoutes.riderShellHome);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.deliveries, captain: false), AppRoutes.riderShellOrders);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.captainHome, captain: true), AppRoutes.captainShellDashboard);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.captainScheduled, captain: true), AppRoutes.captainShellTrips);

      // المسارات الأخرى لا تُعاد توجيهها.
      expect(FeatureFlags.shellRedirectFor(AppRoutes.market, captain: false), isNull);
      expect(FeatureFlags.shellRedirectFor(AppRoutes.ride, captain: false), isNull);
    });
  });
}
