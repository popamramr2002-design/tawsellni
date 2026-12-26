@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/navigation/widgets/kitchen_drawer.dart' show portraitImageProvider;
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';
import 'package:tawsellni/features/profile/presentation/account_screen.dart';

import 'golden_harness.dart';

/// Evidence renders for the kitchen's one-drawer pass, at phone width.
///
/// `RENDER_TAG=before|after` names the file, so the same test renders both sides
/// of the change: the images go to `test/golden/renders/`.
void main() {
  final String tag = Platform.environment['RENDER_TAG'] ?? 'after';

  setUpAll(() async {
    await loadGoldenFonts();
  });

  final Uint8List portraitBytes =
      File('test/golden/fixtures/portrait_stand_in.png').readAsBytesSync();

  ProviderContainer container({String? portrait}) => ProviderContainer(
        overrides: <Override>[
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'u-cook',
              phone: '+201148414661',
              name: 'أم سلمى',
              role: UserRole.cook,
              roles: <UserRole>[UserRole.cook],
              rating: 4.8,
              ratingsCount: 12,
            ),
          ),
          portraitImageProvider.overrideWithValue(
            (String url) => MemoryImage(portraitBytes),
          ),
          myKitchensProvider.overrideWith((Ref ref) async => <CookKitchen>[
                CookKitchen(
                  id: 'k-1',
                  name: 'مطبخ أم سلمى',
                  area: 'فيصل',
                  isOpen: true,
                  memberRole: 'owner',
                  cookPortraitUrl: portrait,
                ),
              ]),
          cookOrdersProvider.overrideWith(
            (Ref ref, String kitchenId) async => <KitchenOrder>[
              KitchenOrder(
                id: 'o-1',
                userId: 'u-1',
                kitchenId: 'k-1',
                status: KitchenOrderStatus.pending,
                total: 223,
                items: const <KitchenOrderItem>[
                  KitchenOrderItem(
                      dishId: 'd-1',
                      name: 'محشي ورق عنب',
                      qty: 1,
                      unitPrice: 95,
                      unit: 'كيلو'),
                  KitchenOrderItem(
                      dishId: 'd-2',
                      name: 'كوارع',
                      qty: 1,
                      unitPrice: 110,
                      unit: 'كيلو'),
                ],
                address: const KitchenAddress(
                  id: 'a-1',
                  label: 'البيت',
                  details: '١٢ شارع العشرين، فيصل',
                  phone: '01012345678',
                ),
                paymentMethod: 'cash',
                createdAt: DateTime(2026, 12, 25, 9, 53),
                customerName: 'منى إبراهيم',
                reference: 'K-0008',
              ),
            ],
          ),
        ],
      );

  testWidgets('kitchen orders with the drawer open', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(const CookOrdersScreen(), container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(CookOrdersScreen),
      matchesGoldenFile('renders/kitchen_drawer_$tag.png'),
    );
  });

  testWidgets('kitchen orders, drawer closed', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(const CookOrdersScreen(), container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await expectLater(
      find.byType(CookOrdersScreen),
      matchesGoldenFile('renders/kitchen_orders_$tag.png'),
    );
  });

  testWidgets('account screen the name opens', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(const AccountScreen(), container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await expectLater(
      find.byType(AccountScreen),
      matchesGoldenFile('renders/kitchen_account_$tag.png'),
    );
  });

  testWidgets('drawer scrolled to the bottom, footer still pinned',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(const CookOrdersScreen(), container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();

    // The footer is outside the scrolling list, so it must not move. Measure it
    // before and after the drag rather than trusting the widget tree.
    final Finder footer = find.byKey(const ValueKey<String>('drawer-item-language'));
    final Offset before = tester.getTopLeft(footer);

    await tester.drag(
      find.descendant(
        of: find.byType(ServiceDrawer),
        matching: find.byType(ListView),
      ),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(footer), before,
        reason: 'the footer is pinned; a footer that scrolls away is no footer');

    await expectLater(
      find.byType(CookOrdersScreen),
      matchesGoldenFile('renders/kitchen_drawer_scrolled_$tag.png'),
    );
  });

  testWidgets('the chosen drawer, at 390', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(const CookOrdersScreen(), container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('renders/kitchen_drawer_final_390.png'),
    );
  });

  testWidgets('the chosen drawer at the largest font the app allows',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container();
    addTearDown(c.dispose);
    await tester.pumpWidget(goldenApp(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          textScaler: TextScaler.linear(1.4),
        ),
        child: const CookOrdersScreen(),
      ),
      container: c,
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('renders/kitchen_drawer_final_large_390.png'),
    );
  });

  Future<void> renderDrawer(
    WidgetTester tester, {
    required String? portrait,
    required double scale,
    required String file,
  }) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer c = container(portrait: portrait);
    addTearDown(c.dispose);
    final Widget screen = scale == 1.0
        ? const CookOrdersScreen()
        : MediaQuery(
            data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
            child: const CookOrdersScreen(),
          );
    await tester.pumpWidget(goldenApp(screen, container: c));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    if (portrait != null) {
      // A golden captured before the image decodes is a picture of nothing. The
      // first test to run pays the decode; precaching makes every run pay it.
      await tester.runAsync(() async {
        await precacheImage(
          MemoryImage(portraitBytes),
          tester.element(find.byType(CookOrdersScreen)),
        );
      });
      await tester.pump();
    }
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold).first, matchesGoldenFile('renders/$file'));
  }

  testWidgets('header with a portrait, at 390', (WidgetTester tester) async {
    await renderDrawer(tester, portrait: 'https://example.test/portrait.png', scale: 1.0, file: 'kitchen_drawer_portrait_390.png');
  });

  testWidgets('header with a portrait, at 1.4x', (WidgetTester tester) async {
    await renderDrawer(tester, portrait: 'https://example.test/portrait.png', scale: 1.4, file: 'kitchen_drawer_portrait_large_390.png');
  });

  testWidgets('header with no portrait, at 390', (WidgetTester tester) async {
    await renderDrawer(tester, portrait: null, scale: 1.0, file: 'kitchen_drawer_letter_390.png');
  });

  testWidgets('header with no portrait, at 1.4x', (WidgetTester tester) async {
    await renderDrawer(tester, portrait: null, scale: 1.4, file: 'kitchen_drawer_letter_large_390.png');
  });
}
