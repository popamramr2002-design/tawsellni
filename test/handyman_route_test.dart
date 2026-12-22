import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/handyman/presentation/handyman_home_screen.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';

/// Handyman ships rider-only while it is under development. A captain must
/// never see the service, even through an old deep link.
void main() {
  Widget app(AppUser? user) {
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
    return ProviderScope(
      overrides: <Override>[currentUserProvider.overrideWithValue(user)],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
        builder: (BuildContext context, Widget? child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  testWidgets('a captain who opens /handyman is sent to the dashboard',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        const AppUser(
          id: 'captain-1',
          phone: '201000000001',
          role: UserRole.captain,
          name: 'كابتن',
          roleSelected: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('marker-captain-dashboard'), findsOneWidget);
    expect(find.byType(HandymanHomeScreen), findsNothing);
  });

  testWidgets('a rider still reaches the handyman screen',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        const AppUser(
          id: 'rider-1',
          phone: '201000000002',
          role: UserRole.rider,
          name: 'راكب',
          roleSelected: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>(HandymanHomeScreen.screenKey)), findsOneWidget);
    expect(find.text('marker-captain-dashboard'), findsNothing);
  });

  test('there is no captain-specific handyman route', () {
    final String router = File('lib/core/router/app_router.dart').readAsStringSync();
    final String routes = File('lib/core/router/routes.dart').readAsStringSync();
    expect(router.contains('/captain/handyman'), isFalse);
    expect(routes.contains("'/captain/handyman'"), isFalse);
    // The only handyman route is the rider one.
    expect(router.contains('AppRoutes.handyman'), isTrue);
  });
}
