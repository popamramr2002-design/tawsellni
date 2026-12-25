import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/router/routes.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/home/presentation/service_unavailable_screen.dart';

/// A service the admin switched off must be unreachable through a link, not
/// only hidden from the rail. This is the screen a deep link lands on.
void main() {
  Widget host() {
    final GoRouter router = GoRouter(
      initialLocation: AppRoutes.serviceUnavailable,
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.serviceUnavailable,
          builder: (_, __) => const ServiceUnavailableScreen(),
        ),
        GoRoute(path: AppRoutes.home, builder: (_, __) => const Scaffold(body: Text('home'))),
      ],
    );
    return ProviderScope(
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        routerConfig: router,
      ),
    );
  }

  testWidgets('a hidden service says so in words and offers the way home', (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pump();
    expect(find.text('الخدمة غير متاحة'), findsOneWidget);
    expect(find.text('رجوع للرئيسية'), findsOneWidget);

    await tester.tap(find.text('رجوع للرئيسية'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
