import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/handyman/presentation/handyman_home_screen.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/navigation/widgets/captain_drawer.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// Section 5 of the Alpha audit — «صنايعي» and «دورات» are rider-only while they
/// are placeholders, and the captain must not be able to reach either.
void main() {
  group('the captain never sees handyman', () {
    testWidgets('the drawer has no handyman entry', (WidgetTester tester) async {
      useTallCaptainScreen(tester, height: 2400);
      final ProviderContainer container = captainDrawerContainer();
      await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
      await tester.pumpAndSettle();
      await openCaptainDrawer(tester, 'dashboard');

      expect(find.byType(CaptainDrawer), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('captain-drawer-item-handyman')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('drawer-item-handyman')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('the drawer never prints the handyman label', (WidgetTester tester) async {
      useTallCaptainScreen(tester, height: 2400);
      final ProviderContainer container = captainDrawerContainer();
      await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
      await tester.pumpAndSettle();
      await openCaptainDrawer(tester, 'dashboard');

      final String label = testL10n.t('drawer_handyman');
      expect(label, isNotEmpty, reason: 'the handyman label must exist for the rider');
      expect(
        find.descendant(of: find.byType(CaptainDrawer), matching: find.text(label)),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('the drawer still lists exactly the eight captain destinations',
        (WidgetTester tester) async {
      useTallCaptainScreen(tester, height: 2400);
      // The school-trips row is shown to captains who enable the school service.
      final ProviderContainer container = captainDrawerContainer(
        captainProfile: const CaptainProfile(
          userId: 'captain-1',
          name: 'كريم',
          schoolServiceEnabled: true,
        ),
      );
      await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
      await tester.pumpAndSettle();
      await openCaptainDrawer(tester, 'dashboard');

      for (final String id in <String>[
        'dashboard',
        'ride_requests',
        'ship_requests',
        'school_trips',
        'earnings',
        'trips_history',
        'notifications',
        'settings',
      ]) {
        expect(
          find.byKey(ValueKey<String>('captain-drawer-item-$id')),
          findsOneWidget,
          reason: id,
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test('no captain file mentions handyman or courses at all', () {
      final List<File> files = Directory('lib/features/captain')
          .listSync(recursive: true)
          .whereType<File>()
          .where((File file) => file.path.endsWith('.dart'))
          .toList();
      expect(files, isNotEmpty);

      for (final File file in files) {
        final String source = file.readAsStringSync();
        expect(source.toLowerCase().contains('handyman'), isFalse, reason: file.path);
        expect(source.contains('/courses'), isFalse, reason: file.path);
      }
    });

    test('the captain drawer registers no service-catalogue entries', () {
      final String drawer = File('lib/features/navigation/widgets/captain_drawer.dart')
          .readAsStringSync();
      expect(drawer.toLowerCase().contains('handyman'), isFalse);
      expect(drawer.contains("'courses'"), isFalse);
      expect(drawer.contains('AppRoutes.courses'), isFalse);
      expect(drawer.contains('AppRoutes.handyman'), isFalse);
    });

    test('there is no captain-scoped route for either placeholder', () {
      final String router = File('lib/core/router/app_router.dart').readAsStringSync();
      final String routes = File('lib/core/router/routes.dart').readAsStringSync();
      for (final String forbidden in <String>[
        '/captain/handyman',
        '/captain/courses',
      ]) {
        expect(router.contains(forbidden), isFalse, reason: forbidden);
        expect(routes.contains("'$forbidden'"), isFalse, reason: forbidden);
      }
    });
  });

  group('the rider still reaches both services', () {
    test('the rider drawer registers handyman and no longer registers courses', () {
      final String drawer = File('lib/features/navigation/widgets/service_drawer.dart')
          .readAsStringSync();
      expect(drawer.contains("DrawerEntry('handyman'"), isTrue);
      expect(drawer.contains('AppRoutes.handyman'), isTrue);
      // دورات is closed, not hidden: nothing in the drawer may point at it.
      expect(drawer.contains("DrawerEntry('courses'"), isFalse);
      expect(drawer.contains('AppRoutes.courses'), isFalse);
    });

    testWidgets('a rider opening /handyman sees the trades',
        (WidgetTester tester) async {
      final GoRouter router = GoRouter(
        initialLocation: '/handyman',
        routes: <RouteBase>[
          GoRoute(path: '/handyman', builder: (_, __) => const HandymanHomeScreen()),
          GoRoute(
            path: '/captain/dashboard',
            builder: (_, __) => const Scaffold(body: Text('marker-captain-dashboard')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            currentUserProvider.overrideWithValue(
              const AppUser(
                id: 'rider-1',
                phone: '201000000002',
                role: UserRole.rider,
                name: 'راكب',
                roleSelected: true,
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
            builder: (BuildContext context, Widget? child) => Directionality(
              textDirection: TextDirection.rtl,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(HandymanHomeScreen), findsOneWidget);
      // The trade rail is outside the async list, so it is there on the first
      // frame: the rider reaches the service itself, not a coming-soon body.
      expect(
        find.byKey(const ValueKey<String>('handyman-trade-all')),
        findsOneWidget,
      );
      expect(find.text('marker-captain-dashboard'), findsNothing);
    });
  });
}
