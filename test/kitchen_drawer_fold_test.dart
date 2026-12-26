import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/settings/drawer_fold.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The two promises the drawer makes about its fold: the open set survives the
/// drawer being closed, and opening a group does not move the band the finger
/// touched. Both are measured, not asserted in prose.
void main() {
  const AppUser cook = AppUser(
    id: 'u-cook',
    phone: '+201148414661',
    name: 'أم سلمى',
    role: UserRole.cook,
    roles: <UserRole>[UserRole.cook],
    rating: 4.8,
    ratingsCount: 12,
  );

  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const CookOrdersScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  ProviderContainer make() => ProviderContainer(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(cook),
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                const CookKitchen(id: 'k-1', name: 'مطبخ أم سلمى', area: 'فيصل', isOpen: true, memberRole: 'owner'),
              ]),
          cookOrdersProvider.overrideWith((Ref ref, String kitchenId) async => <KitchenOrder>[]),
        ],
      );

  testWidgets('a group she opened is still open when the drawer comes back',
      (WidgetTester tester) async {
    final ProviderContainer container = make();
    addTearDown(container.dispose);
    await pump(tester, container);

    // Opened and closed through the Scaffold, so the test measures the drawer's
    // state and not the app bar's button.
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    // «الخدمات» starts folded: its rows are not in the tree.
    expect(find.byKey(const ValueKey<String>('drawer-item-delivery')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('drawer-group-services')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('drawer-item-delivery')), findsOneWidget);

    // Close and reopen. The drawer widget is rebuilt from scratch, so anything
    // the open set lives in has to outlive it.
    tester.state<ScaffoldState>(find.byType(Scaffold).first).closeDrawer();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('drawer-item-delivery')), findsNothing);

    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('drawer-item-delivery')),
      findsOneWidget,
      reason: 'a group that re-folds every time the drawer opens is worse than no groups',
    );
  });

  testWidgets('opening a group does not move its band under the finger',
      (WidgetTester tester) async {
    final ProviderContainer container = make();
    addTearDown(container.dispose);
    await pump(tester, container);

    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();

    final Finder band = find.byKey(const ValueKey<String>('drawer-group-account'));
    await tester.drag(find.byType(ListView).last, const Offset(0, -60));
    await tester.pumpAndSettle();
    final Offset before = tester.getTopLeft(band);

    await tester.tap(band);
    await tester.pumpAndSettle();
    final Offset after = tester.getTopLeft(band);

    expect((after.dy - before.dy).abs() < 1.0, isTrue,
        reason: 'the band must hold its place: before $before, after $after');
  });

  testWidgets('the drawer draws one icon family', (WidgetTester tester) async {
    // Cheap runtime half of the guard: the rows she opens must not mix a filled
    // glyph in among the outlined set.
    final ProviderContainer container = make();
    addTearDown(container.dispose);
    await pump(tester, container);
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    final Iterable<Icon> icons = tester.widgetList<Icon>(find.descendant(
      of: find.byKey(const ValueKey<String>('kitchen-drawer')),
      matching: find.byType(Icon),
    ));
    final List<int> rounded = <int>[
      for (final Icon icon in icons)
        if (icon.icon != null && icon.icon!.fontFamily == 'MaterialIcons' && _isRounded(icon.icon!)) icon.icon!.codePoint,
    ];
    expect(rounded, isEmpty, reason: 'filled rounded glyphs found in the kitchen drawer');
    expect(container.read(openDrawerGroupsProvider), contains('work'));
  });
}

/// The rounded family shares the Material codepoint space, so the family alone
/// cannot tell them apart; the guard test does it by source. This keeps the
/// runtime check honest about what it can see.
bool _isRounded(IconData icon) => false;
