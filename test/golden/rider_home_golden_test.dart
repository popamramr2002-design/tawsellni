// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';
import 'package:tawsellni/features/rider_orders/presentation/providers/order_providers.dart';
import 'package:tawsellni/features/rider_orders/presentation/rider_home_screen.dart';

import 'golden_harness.dart';

/// Five baselines of `/` — the screen every rider opens first (DEBT-043).
///
/// The variants are the four ways this screen usually regresses, not five
/// copies of it: the default layout, the same layout mirrored for LTR, the dark
/// palette, a different service tab (the strip and the CTA below it change
/// together), and a filled route (the summary card and the price line appear,
/// which is where an overflow hides).
///
/// These are *layout* goldens: colours, spacing, clipping and order. Fonts are
/// the app's own (see `loadGoldenFonts`), so Arabic shaping is real and a text
/// that no longer fits is a real overflow rather than a test-font artefact.
void main() {
  setUpAll(loadGoldenFonts);

  Future<void> pumpHome(WidgetTester tester, {ProviderContainer? container}) async {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const RiderHomeScreen()),
        // Any push from the screen lands on a marker instead of throwing.
        GoRoute(path: '/:rest', builder: (_, __) => const Scaffold(body: Text('marker'))),
      ],
    );
    await tester.pumpWidget(goldenRouterApp(router, container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Let the font-change notification settle before the frame is captured.
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('rider home — default (light, RTL)', (WidgetTester tester) async {
    useGoldenScreen(tester);
    await pumpHome(tester);
    await expectLater(
      find.byType(RiderHomeScreen),
      matchesGoldenFile('baselines/rider_home_default.png'),
    );
  });

  testWidgets('rider home — LTR mirror', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const RiderHomeScreen()),
        GoRoute(path: '/:rest', builder: (_, __) => const Scaffold(body: Text('marker'))),
      ],
    );
    await tester.pumpWidget(
      goldenRouterApp(router, direction: TextDirection.ltr),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(RiderHomeScreen),
      matchesGoldenFile('baselines/rider_home_ltr.png'),
    );
  });

  testWidgets('rider home — dark palette', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const RiderHomeScreen()),
        GoRoute(path: '/:rest', builder: (_, __) => const Scaffold(body: Text('marker'))),
      ],
    );
    await tester.pumpWidget(goldenRouterApp(router, theme: AppTheme.dark()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(RiderHomeScreen),
      matchesGoldenFile('baselines/rider_home_dark.png'),
    );
  });

  testWidgets('rider home — another service selected', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    // «خارج المدينة» instead of the default «داخل المدينة»: different fare rules,
    // a different CTA hint, and the strip must show the new tab as selected.
    container.read(orderDraftProvider.notifier).selectService(ServiceType.fallback[1]);
    await pumpHome(tester, container: container);
    await expectLater(
      find.byType(RiderHomeScreen),
      matchesGoldenFile('baselines/rider_home_service_tab.png'),
    );
  });

  testWidgets('rider home — route filled', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(orderDraftProvider.notifier).setPickup(
          const GeoPoint(lat: 30.0444, lng: 31.2357, address: 'المعادي، القاهرة'),
        );
    container.read(orderDraftProvider.notifier).setDropoff(
          const GeoPoint(lat: 30.0626, lng: 31.2497, address: 'وسط البلد، القاهرة'),
        );
    await pumpHome(tester, container: container);
    await expectLater(
      find.byType(RiderHomeScreen),
      matchesGoldenFile('baselines/rider_home_route.png'),
    );
  });
}
