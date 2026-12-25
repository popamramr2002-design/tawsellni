import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

/// Router harness for the Part I navigation tests.
///
/// Every destination is a marker instead of the real screen: the test is about
/// which route the drawer/home card opens, and building the real screen would
/// drag its own providers and streams into the assertion.
Widget navigationApp({
  required Widget home,
  String initial = '/home',
  GoRouter? router,
  AppUser? user,
}) {
  final GoRouter appRouter = router ??
      GoRouter(
        initialLocation: initial,
        routes: <RouteBase>[
          GoRoute(path: '/home', builder: (_, __) => home),
          GoRoute(
            path: '/service/:code/details',
            builder: (_, GoRouterState state) => Scaffold(
              body: Text('marker-service-details-${state.pathParameters['code']}'),
            ),
          ),
          GoRoute(
            path: '/ride',
            builder: (_, __) => const Scaffold(body: Text('marker-ride')),
          ),
          GoRoute(
            path: '/ride/intra',
            builder: (_, __) => const Scaffold(body: Text('marker-ride-intra')),
          ),
          GoRoute(
            path: '/ride/inter',
            builder: (_, __) => const Scaffold(body: Text('marker-ride-inter')),
          ),
          GoRoute(
            path: '/market',
            builder: (_, __) => const Scaffold(body: Text('marker-market')),
          ),
          GoRoute(
            path: '/handyman',
            builder: (_, __) => const Scaffold(body: Text('marker-handyman')),
          ),
          GoRoute(
            path: '/wallet',
            builder: (_, __) => const Scaffold(body: Text('marker-wallet')),
          ),
          GoRoute(
            path: '/orders',
            builder: (_, __) => const Scaffold(body: Text('marker-orders')),
          ),
          GoRoute(
            path: '/notifications',
            builder: (_, __) => const Scaffold(body: Text('marker-notifications')),
          ),
          GoRoute(
            path: '/settings',
            builder: (_, __) => const Scaffold(body: Text('marker-settings')),
          ),
          GoRoute(
            path: '/account',
            builder: (_, __) => const Scaffold(body: Text('marker-account')),
          ),
        ],
      );
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      // A rider session, so the drawer header and the role-gated screens do not
      // initialise the auth backend just to answer who is signed in.
      currentUserProvider.overrideWithValue(
        user ??
            const AppUser(
              id: 'rider-test',
              phone: '201000000000',
              role: UserRole.rider,
              name: 'راكب',
              roleSelected: true,
            ),
      ),
      // The drawer asks for the unread badge; no test needs the support backend.
      notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: appRouter,
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

/// Opens the drawer from the app bar and waits for its slide animation.
Future<void> openDrawer(WidgetTester tester, String serviceId) async {
  await tester.tap(find.byKey(ValueKey<String>('drawer-btn-$serviceId')));
  await tester.pumpAndSettle();
}
