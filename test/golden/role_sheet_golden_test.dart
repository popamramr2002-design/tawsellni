@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/providers/captain_providers.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/navigation/widgets/service_scaffold.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';

import 'golden_harness.dart';

/// The two captures the drawer change has to show: the drawer with one role row
/// and the account group whole at 360x800, and the sheet that row opens.
///
/// A captain who also cooks is the interesting account: he holds two roles, so
/// «الدور الحالي» and «أدوارك» both have a row, and «أضف دور» still has two
/// roles he does not hold.
void main() {
  setUpAll(loadGoldenFonts);

  const AppUser cookCaptain = AppUser(
    id: 'golden-captain',
    phone: '201000000011',
    role: UserRole.captain,
    roles: <UserRole>[UserRole.rider, UserRole.captain],
    name: 'كريم',
    roleSelected: true,
  );

  ProviderContainer container() {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.pending);
    return ProviderContainer(
      overrides: <Override>[
        currentUserProvider.overrideWithValue(cookCaptain),
        captainProfileProvider.overrideWith(
          (Ref ref) async =>
              const CaptainProfile(userId: 'golden-captain', name: 'كريم'),
        ),
        notificationsProvider
            .overrideWith((Ref ref) async => const <AppNotification>[]),
      ],
    );
  }

  GoRouter router() => GoRouter(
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

  /// The harness's router app with the debug banner off: the banner is the
  /// only thing in these two captures that is not the app.
  Widget app(ProviderContainer scope) {
    AppColors.setDark(false);
    return UncontrolledProviderScope(
      container: scope,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        routerConfig: router(),
        builder: (BuildContext context, Widget? child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  testWidgets('drawer — one role row, account group whole at 360x800',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer scope = container();
    addTearDown(scope.dispose);

    await tester.pumpWidget(app(scope));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester
        .tap(find.byKey(const ValueKey<String>('captain-drawer-btn-home')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(ServiceScaffold),
      matchesGoldenFile('baselines/drawer_roles_row_ar.png'),
    );
  });

  testWidgets('role sheet — open at 360x800', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer scope = container();
    addTearDown(scope.dispose);

    await tester.pumpWidget(app(scope));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester
        .tap(find.byKey(const ValueKey<String>('captain-drawer-btn-home')));
    await tester.pumpAndSettle();
    await tester.tap(
        find.byKey(const ValueKey<String>('captain-drawer-item-switch-role')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('baselines/role_sheet_open_ar.png'),
    );
  });
}
