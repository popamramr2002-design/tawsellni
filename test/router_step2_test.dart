import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/router/shells.dart';
import 'package:tawsellni/core/router/step2_routes.dart';
import 'package:tawsellni/features/_placeholders/placeholder_screen.dart';
import 'package:tawsellni/features/rides/presentation/ride_tracking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';

/// Phase A — Step 2: every new route opens, every shell has four tabs, and the
/// `use_new_shells` flag picks between the old and the new shells.
void main() {
  setUp(FeatureFlags.resetDefaults);

  group('كل المسارات تفتح الشاشة الحقيقية — لا «قيد التطوير»', () {
    /// The paths that used to fall back to [PlaceholderScreen] when their
    /// rollout flag was off. A stale `false` row in `app_settings` hid every one
    /// of these from real users, so this list is now a regression guard: the
    /// flags must not decide which screen a route opens.
    const List<String> realScreens = <String>[
      '/ride/intra',
      '/ride/inter',
      '/ride/tracking/r1',
      '/ride/chat/r1',
      '/ride/rating/r1',
      '/ship',
      '/ship/tracking/s1',
      '/grocery',
      '/grocery/product/p1',
      '/grocery/order/o1',
      '/cart',
      '/checkout',
      '/school/add-student',
      '/school/tracking/st1',
      '/school/invoices',
      '/parent/dashboard',
      '/parent/absence/st1',
      '/parent/chat/l1',
      '/captain/pin/t1',
      '/captain/school-trip/l1',
      '/captain/vehicle',
      '/captain/stats',
      '/captain/withdraw',
    ];

    /// Only two screens genuinely do not exist yet.
    const List<String> realPlaceholders = <String>[
      '/coupons',
      '/parent/student/st1',
    ];

    Widget app(String path) {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[mapTilesEnabledProvider.overrideWithValue(false)],
      );
      addTearDown(container.dispose);
      final GoRouter router = GoRouter(
        initialLocation: path,
        routes: step2PlaceholderRoutes(),
      );
      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      );
    }

    for (final String path in realScreens) {
      testWidgets(path, (WidgetTester tester) async {
        await tester.pumpWidget(app(path));
        await tester.pump(const Duration(milliseconds: 350));

        expect(tester.takeException(), isNull);
        expect(
          find.byType(PlaceholderScreen),
          findsNothing,
          reason: '$path ما زال يفتح شاشة «قيد التطوير»',
        );
      });
    }

    for (final String path in realPlaceholders) {
      testWidgets('$path (لم تُبنَ بعد)', (WidgetTester tester) async {
        await tester.pumpWidget(app(path));
        await tester.pump(const Duration(milliseconds: 350));

        expect(tester.takeException(), isNull);
        expect(find.byType(PlaceholderScreen), findsOneWidget);
      });
    }

    testWidgets('تمرير args عبر extra يصل للشاشة', (WidgetTester tester) async {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[mapTilesEnabledProvider.overrideWithValue(false)],
      );
      addTearDown(container.dispose);
      final GoRouter router = GoRouter(
        initialLocation: AppRoutes.ride,
        routes: step2PlaceholderRoutes(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      router.go(AppRoutes.rideTracking('trip-42'),
          extra: const RideRouteArgs(id: 'trip-42'));
      await tester.pump(const Duration(milliseconds: 350));

      // The id reaches the real tracking screen rather than a placeholder.
      expect(find.byType(PlaceholderScreen), findsNothing);
      expect(find.byType(RideTrackingScreen), findsOneWidget);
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
