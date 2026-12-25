@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/navigation/widgets/service_scaffold.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

import 'golden_harness.dart';

/// One baseline of the drawer in Arabic, because the drawer is now the only
/// cross-service navigation: a clipped row or a stray LTR chevron here hides a
/// destination on every screen at once.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('service drawer — open (Arabic, RTL)',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, __) => const ServiceScaffold(
            serviceId: 'home',
            title: 'الرئيسية',
            body: SizedBox.shrink(),
          ),
        ),
        GoRoute(
            path: '/:rest',
            builder: (_, __) => const Scaffold(body: Text('marker'))),
      ],
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        notificationsProvider
            .overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(goldenRouterApp(router, container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey<String>('drawer-btn-home')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(ServiceScaffold),
      matchesGoldenFile('baselines/drawer_open_ar.png'),
    );
  });
}
