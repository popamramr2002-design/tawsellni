import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/core/widgets/state_views.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';

/// The cook panel is reachable when the owner answer is unknown (a failed read
/// must not lock her out), it has its own error rather than a refusal, and it
/// carries the same drawer the customer side has.
class _BrokenKitchens extends DemoKitchenRepository {
  @override
  Future<List<CookKitchen>> myKitchens() async =>
      throw const KitchenException('offline');
}

class _NoKitchens extends DemoKitchenRepository {
  @override
  Future<List<CookKitchen>> myKitchens() async => const <CookKitchen>[];
}

void main() {
  Future<void> pump(WidgetTester tester, KitchenRepository repo) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CookOrdersScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a failed kitchens read is the panel\'s own error, not a refusal',
      (WidgetTester tester) async {
    await pump(tester, _BrokenKitchens());
    expect(tester.takeException(), isNull);
    // Her panel is on screen and says what is wrong, with a way to retry.
    // The three-tab bar under it is gone: her menu, her hours and her shop's
    // details are rows in the drawer now, so the panel is the only bar-less
    // screen she has and nothing here should expect a second navigation.
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-open-menu')), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-logout')), findsNothing);
    expect(find.text('مش قادرين نعرف حالة مطبخك دلوقتي.'), findsNothing);
    expect(find.byType(ErrorState), findsOneWidget);
  });

  testWidgets('the cook panel has the shared drawer', (WidgetTester tester) async {
    await pump(tester, _NoKitchens());
    final Finder button = find.byKey(const ValueKey<String>('drawer-btn-cook-orders'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(ServiceDrawer), findsOneWidget);
  });
}
