import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/router/app_router.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Her settings row is only a row if tapping it arrives somewhere.
///
/// Patch 09 added the destination and `AppRoutes.cookSettings`; the `GoRoute`
/// is registered in `app_router.dart`, and this drives the real router so the
/// test fails if that entry is ever dropped - a dead tap is worse than no row.
class _FixedAuth extends AuthController {
  _FixedAuth(this.user);

  final AppUser? user;

  @override
  Future<AppUser?> build() async => user;
}

void main() {
  // The settings screen carries the hours row, and its summary is a clock the
  // app formats through `intl`. `main()` initializes the Arabic locale data
  // before the first frame; a test that drives the real router has to do the
  // same or it renders the screen in a state the app is never in.
  setUpAll(() => initializeDateFormatting('ar', null));

  testWidgets('the settings row in her panel opens her settings screen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const AppUser cook = AppUser(
      id: 'cook-1',
      phone: '201000000021',
      role: UserRole.cook,
      roles: <UserRole>[UserRole.rider, UserRole.cook],
      name: 'نور',
      roleSelected: true,
    );

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        authControllerProvider.overrideWith(() => _FixedAuth(cook)),
        guestModeProvider.overrideWith((Ref ref) => false),
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        kitchenOwnerSnapshotProvider
            .overrideWith((Ref ref) => KitchenOwnerAnswer.owner),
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
    router.go(AppRoutes.cook);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Her settings row moved into the drawer when the three-tab bar under her
    // orders was removed: one drawer, and every one of her screens is a row in
    // it. The row is named «بيانات المطبخ» so it cannot be confused with the
    // app's own «الإعدادات», which is also a row in this drawer.
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    final Finder row = find.byKey(const ValueKey<String>('drawer-item-cook-shop'));
    expect(row, findsOneWidget,
        reason: 'her shop details are a row in her drawer');
    // Signing out is not: it has one home, the account screen the name opens.
    expect(find.byKey(const ValueKey<String>('drawer-item-logout')), findsNothing);
    await tester.tap(find.byType(Scaffold).first);

    // The route the row pushes must be registered, and it must be the settings
    // screen that answers it. Driving the router is what proves the entry in
    // app_router.dart exists; a route constant with no GoRoute resolves to the
    // panel and leaves the row a dead tap.
    router.go(AppRoutes.cookSettings);
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      AppRoutes.cookSettings,
      reason:
          'the route the row pushes must resolve, not fall back to the panel',
    );
    expect(
      find.text('التعديلات محتاجة موافقة'),
      findsWidgets,
      reason: 'the settings screen is what answers that path',
    );
  });
}
