import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/rider_orders/data/platform_services.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

/// The path a person walks: home, swipe the services row, tap أكل بيتي.
///
/// Everything else this night tested was a cold load of `#/kitchens`, which
/// proves the router can build the storefront and says nothing about the tap.
/// A phone at 390 wide starts with أكل off the left edge, so the row has to be
/// swiped before it can be tapped — this test walks exactly that, and then
/// asserts the kitchen card is on screen without any resize.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // The rail is built from the admin's `services` table, and a test has no
    // admin: seed the two the launch ships with plus أكل بيتي, which is the one
    // this test taps. Restored after the test so no other test sees them.
    PlatformServicesCatalog.setActiveForTest(<PlatformService>[
      PlatformService(
        code: 'kitchens',
        name: 'أكل بيتي',
        sortOrder: 1,
      ),
      PlatformService(
        code: 'ride',
        name: 'توصيل الركاب',
        sortOrder: 2,
      ),
    ]);
  });

  tearDown(() => PlatformServicesCatalog.setActiveForTest(null));

  testWidgets('tapping أكل بيتي from home draws the kitchen card at 390 wide',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final GoRouter router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.home,
          builder: (_, __) => const HomeScreen(),
        ),
        GoRoute(
          path: AppRoutes.kitchens,
          builder: (_, __) => const KitchensHomeScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(
          const AppUser(
            id: 'rider-test',
            phone: '201000000000',
            role: UserRole.rider,
            name: 'راكب',
            roleSelected: true,
          ),
        ),
        notificationsProvider.overrideWith((Ref ref) async => const <AppNotification>[]),
        // The storefront reads this one; the demo repository keeps the test off
        // the network and answers with kitchens the same shape as production.
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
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
    await tester.pump();

    final Finder tile = find.byKey(const ValueKey<String>('home-card-kitchens'));
    expect(tile, findsOneWidget, reason: 'home no longer offers أكل بيتي');

    // At 390 the rail starts with the first tile on the right edge, so the
    // tile has to be swiped into view before a finger can reach it. The drag
    // direction is not hard-coded: it nudges the rail and stops as soon as the
    // tile is fully inside the viewport.
    for (int attempt = 0; attempt < 8; attempt++) {
      final Rect rect = tester.getRect(tile);
      if (rect.left >= 0 && rect.right <= 390) break;
      await tester.drag(
        find.byWidgetPredicate(
          (Widget widget) => widget is Scrollable && widget.axisDirection == AxisDirection.left,
        ),
        Offset(attempt < 4 ? 140 : -140, 0),
      );
      await tester.pump();
    }
    final Rect placed = tester.getRect(tile);
    expect(placed.left >= 0 && placed.right <= 390, isTrue,
        reason: 'the أكل tile never came into view: $placed');

    await tester.tap(tile);
    await tester.pump();
    // Not pumpAndSettle: the loading skeleton repeats forever by design.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.byType(KitchenCard),
      findsWidgets,
      reason: 'the tap reached the storefront but it painted no card',
    );
    expect(find.byType(KitchensHomeScreen), findsOneWidget);
  });
}
