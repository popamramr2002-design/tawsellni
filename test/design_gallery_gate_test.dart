import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/router/app_router.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The design gallery is admin-only.
///
/// Unlinked is not unreachable: the URL is guessable, and a page that renders
/// every component in the system is not something a customer should find. The
/// gate is in the router, so this drives the router rather than a throwaway
/// copy of it - a test of the shape of a guard proves nothing about the guard.
class _FixedAuth extends AuthController {
  _FixedAuth(this.user);

  final AppUser? user;

  @override
  Future<AppUser?> build() async => user;
}

void main() {
  Future<GoRouter> routerFor(WidgetTester tester, AppUser? user) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        authControllerProvider.overrideWith(() => _FixedAuth(user)),
        guestModeProvider.overrideWith((Ref ref) => false),
        kitchenOwnerSnapshotProvider
            .overrideWith((Ref ref) => KitchenOwnerAnswer.notOwner),
      ],
    );
    addTearDown(container.dispose);
    final GoRouter router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('a signed-out visitor is sent away from the gallery',
      (WidgetTester tester) async {
    final GoRouter router = await routerFor(tester, null);
    router.go(AppRoutes.designSystem);
    await tester.pump();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      isNot(AppRoutes.designSystem),
    );
  });

  testWidgets('a signed-in customer is sent away from the gallery',
      (WidgetTester tester) async {
    final GoRouter router = await routerFor(
      tester,
      const AppUser(id: 'customer-1', phone: '201000000001'),
    );
    router.go(AppRoutes.designSystem);
    await tester.pump();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      isNot(AppRoutes.designSystem),
    );
  });

  testWidgets('an admin opens the gallery', (WidgetTester tester) async {
    final GoRouter router = await routerFor(
      tester,
      const AppUser(id: 'admin-1', phone: '201000000002', role: UserRole.admin, roles: <UserRole>[UserRole.admin], roleSelected: true),
    );
    router.go(AppRoutes.designSystem);
    await tester.pump();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      AppRoutes.designSystem,
    );
  });
}
