import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Her wallet door.
///
/// By the collection model the food money reaches her wallet and she withdraws
/// it herself. Her panel showed the orders she was owed for and had nowhere to
/// go and see what she had earned, so this holds the door open — and holds it
/// open through the real router, because a door that renders but navigates
/// nowhere is the failure this test exists to catch.
void main() {
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GoRouter router = GoRouter(
      initialLocation: AppRoutes.cook,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.cook,
          builder: (_, __) => const CookOrdersScreen(),
        ),
        GoRoute(
          path: AppRoutes.wallet,
          builder: (_, __) => const Scaffold(
            body: Text('wallet-screen', key: ValueKey<String>('wallet-stub')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        ],
        child: MaterialApp.router(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    // The panel's orders come from an async read: two pumps leave the skeleton
    // on screen and the cards untested.
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('her panel carries a wallet door', (WidgetTester tester) async {
    await pump(tester);

    expect(find.byKey(const ValueKey<String>('cook-wallet-door')), findsOneWidget);
    expect(find.text('محفظتك'), findsOneWidget);
    expect(
      find.text('فلوس الأكل بتوصلك هنا، وتقدر تسحبها في أي وقت.'),
      findsOneWidget,
    );
  });

  testWidgets('the door opens the wallet, not a dead end', (WidgetTester tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey<String>('cook-wallet-door')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('wallet-stub')), findsOneWidget);
  });
  testWidgets('her card shows the food, never the order total',
      (WidgetTester tester) async {
    await pump(tester);

    // The demo order is 95 + 110 of food inside a 223 order: the other 18 is
    // delivery and the platform's service fee. She is paid on the food, so the
    // card must print 205 and must not print 223 — the same rule the detail
    // sheet follows, on the card she reads first.
    expect(find.text('223.00 ج.م'), findsNothing);
    expect(find.text('205.00 ج.م'), findsWidgets);
    expect(find.text('إجمالي الأكل المستحق لك'), findsWidgets);
  });
}
