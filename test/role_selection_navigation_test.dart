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
import 'package:tawsellni/features/auth/presentation/role_details_screen.dart';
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
          path: AppRoutes.roleDetails,
          builder: (_, __) => const RoleDetailsScreen(),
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

  // The picker hands the person to the one form — a picture, the name and the
  // mobile — and the form hands him to his papers. The card is one card for
  // «كابتن / مندوب», so the tap is on the merged name.
  testWidgets('choosing كابتن / مندوب opens the form with a vehicle card',
      (WidgetTester tester) async {
    await tester.pumpWidget(appFor(tester));
    await tester.pumpAndSettle();

    await tester.tap(find.text('كابتن / مندوب'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('role-continue')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(RoleDetailsScreen), findsOneWidget);
    // A driver's form asks for the vehicle; one card is open from the start.
    expect(find.byKey(const ValueKey<String>('role-details-vehicle-card-0')),
        findsOneWidget);
    // The add-another option sits under the card, so the list is scrolled to it
    // rather than assumed to be on the first screenful.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('role-details-add-vehicle')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('role-details-add-vehicle')),
        findsOneWidget);
  });

  testWidgets('choosing راكب opens the form with nothing about vehicles',
      (WidgetTester tester) async {
    await tester.pumpWidget(appFor(tester));
    await tester.pumpAndSettle();

    await tester.tap(find.text('راكب'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('role-continue')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(RoleDetailsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-details-vehicle-card-0')),
        findsNothing);
    expect(find.byKey(const ValueKey<String>('role-details-add-vehicle')),
        findsNothing);
  });
}
