import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/rider_registration_screen.dart';
import 'package:tawsellni/features/auth/presentation/role_activation_screen.dart';
import 'package:tawsellni/features/auth/presentation/role_selection_screen.dart';
import 'package:tawsellni/features/docs/presentation/captain_registration_screen.dart';

void main() {
  setUp(() {
    DemoStore.instance.sessionUser = const AppUser(
      id: DemoStore.riderId,
      phone: '',
      name: 'مستخدم جديد',
      rating: 5,
      ratingsCount: 0,
      roleSelected: false,
    );
  });

  Widget appFor(WidgetTester tester) {
    final ProviderContainer container = ProviderContainer();
    addTearDown(container.dispose);
    final GoRouter router = GoRouter(
      initialLocation: AppRoutes.role,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.role,
          builder: (_, __) => const RoleSelectionScreen(),
        ),
        GoRoute(
          path: AppRoutes.roleActivation,
          builder: (_, __) => const RoleActivationScreen(),
        ),
        GoRoute(
          path: AppRoutes.captainRegistration,
          builder: (_, __) => const CaptainRegistrationScreen(),
        ),
        GoRoute(
          path: AppRoutes.riderRegistration,
          builder: (_, GoRouterState state) => RiderRegistrationScreen(
            fromSignup: state.uri.queryParameters['signup'] == '1',
          ),
        ),
      ],
    );
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
        builder: (BuildContext context, Widget? child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  testWidgets('choosing captain opens captain registration', (WidgetTester tester) async {
    await tester.pumpWidget(appFor(tester));
    await tester.pumpAndSettle();

    await tester.tap(find.text('كابتن'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('role-continue')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(RoleActivationScreen), findsOneWidget);
  });

  testWidgets('choosing rider opens rider registration', (WidgetTester tester) async {
    await tester.pumpWidget(appFor(tester));
    await tester.pumpAndSettle();

    await tester.tap(find.text('راكب'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('role-continue')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(RoleActivationScreen), findsOneWidget);
  });
}
