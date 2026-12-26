import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';

import 'support/navigation_harness.dart';

/// Part I — the drawer is the only cross-service navigation.
void main() {
  // The ratings archive prints «السبت 26 ديسمبر», and `Dates` goes through intl.
  setUpAll(() => initializeDateFormatting('ar', null));

  testWidgets('opens from the Home app bar', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await openDrawer(tester, 'home');

    expect(find.byType(ServiceDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('service-drawer')), findsOneWidget);
  });

  testWidgets('the passenger has a door to his own approved ratings',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    // Under «الحساب», beside the wallet and the orders: the customer's own
    // ratings, which he had no way to reach before — the archive existed only
    // on the captain's profile.
    final Finder row = find.byKey(const ValueKey<String>('drawer-item-my-ratings'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('تقييماتي')),
      findsOneWidget,
    );

    // It opens the archive, not a page of its own: the same sheet the captain's
    // profile opens, so both sides read the same list the same way.
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('التقييمات'), findsWidgets);
    expect(find.textContaining('المعتمد بس'), findsOneWidget);
  });

  testWidgets('lists the ride service and أكل بيتي in the sidebar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    expect(find.text('الخدمات'), findsOneWidget);
    expect(find.text('الحساب'), findsOneWidget);

    // Only the passenger (ride) service is shown in the sidebar for the launch;
    // the other services stay registered but hidden (see kShowAllRiderServices).
    for (final String id in <String>['delivery']) {
      expect(find.byKey(ValueKey<String>('drawer-item-$id')), findsOneWidget);
    }
    for (final String id in <String>['ship', 'market', 'handyman']) {
      expect(find.byKey(ValueKey<String>('drawer-item-$id')), findsNothing);
    }
    // Home also names these services on its cards, so the labels are matched
    // inside the drawer itself.
    Finder inDrawer(String label) => find.descendant(
          of: find.byType(ServiceDrawer),
          matching: find.text(label),
        );
    expect(inDrawer('توصيل'), findsOneWidget);
    // «أكل بيتي» is a launched product with a storefront, a cart and a
    // checkout, and it had no row here at all: a signed-in customer could only
    // reach the kitchens from a card on Home. It is deliberately outside
    // kShowAllRiderServices, so the three unlaunched services stay hidden while
    // this one is a row.
    expect(find.byKey(const ValueKey<String>('drawer-item-kitchens')), findsOneWidget);
    expect(inDrawer('أكل بيتي'), findsOneWidget);
    for (final String id in <String>['wallet', 'orders', 'notifications', 'settings']) {
      expect(find.byKey(ValueKey<String>('drawer-item-$id')), findsOneWidget);
    }
  });

  testWidgets('hides the rider handyman placeholder from the sidebar', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    expect(find.byKey(const ValueKey<String>('drawer-item-handyman')), findsNothing);
    expect(
      find.descendant(of: find.byType(ServiceDrawer), matching: find.text('صنايعي')),
      findsNothing,
    );
  });

  testWidgets('highlights the open screen', (WidgetTester tester) async {
    // A tall surface so the six service rows and the four account rows are all
    // built; the list is lazy and would leave the last rows unmounted.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(home: const HomeScreen(), initial: '/home'));
    await tester.pump();
    await openDrawer(tester, 'home');

    Material materialOf(String id) => tester.widget<Material>(
          find.ancestor(
            of: find.byKey(ValueKey<String>('drawer-item-$id')),
            matching: find.byType(Material),
          ).first,
        );

    expect(materialOf('settings').color, Colors.transparent);
    // Nothing is active on Home, so no row is painted with the soft tint.
    for (final String id in <String>[
      'delivery',
      'wallet',
      'orders',
    ]) {
      expect(materialOf(id).color, isNot(AppColors.primarySoft));
    }
  });

  testWidgets('opens the tapped destination and closes the drawer',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-delivery')));
    await tester.pumpAndSettle();

    expect(find.text('marker-ride-intra'), findsOneWidget);
    expect(find.byType(ServiceDrawer), findsNothing);
  });

  testWidgets('asks before logging out', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-logout')));
    await tester.pumpAndSettle();

    expect(find.text('هل تريد تسجيل الخروج؟'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-logout-confirm')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('drawer-logout-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('هل تريد تسجيل الخروج؟'), findsNothing);
  });

  // ---- The role rule (lib/features/navigation/role_navigation.dart) ----
  //
  // The same rule the captain drawer follows, so the two menus cannot drift
  // apart: a role the account holds is its work, a role it does not hold is the
  // invitation to take it.

  testWidgets('a rider is invited to the roles he does not hold, and the agent tab is not one of them',
      (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.none);
    addTearDown(() {
      DemoKitchenRepository.ownerStatus =
          const KitchenOwnerStatus(state: KitchenOwnerState.none);
    });
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(
      home: const HomeScreen(),
      user: const AppUser(
        id: 'rider-test',
        phone: '201000000000',
        name: 'راكب',
        roleSelected: true,
      ),
    ));
    await tester.pump();
    await openDrawer(tester, 'home');

    // The drawer carries one role row. He holds the rider role and neither of
    // the others, so both are under «أضف دور» in the sheet and neither is a
    // switch.
    expect(find.byKey(const ValueKey<String>('drawer-item-switch-role')), findsOneWidget);
    expect(find.text('تبديل الدور'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-switch-role')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-captain')), findsOneWidget);
    expect(find.text('كن كابتن'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-add-become-delivery-agent')),
      findsOneWidget,
    );
    expect(find.text('كن مندوب توصيل'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-captain')), findsNothing);
  });

  testWidgets('a rider who also holds the captain role gets the captain work, not an invitation',
      (WidgetTester tester) async {
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.none);
    addTearDown(() {
      DemoKitchenRepository.ownerStatus =
          const KitchenOwnerStatus(state: KitchenOwnerState.none);
    });
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(navigationApp(
      home: const HomeScreen(),
      user: const AppUser(
        id: 'rider-test',
        phone: '201000000000',
        name: 'راكب',
        roles: <UserRole>[UserRole.rider, UserRole.captain],
        roleSelected: true,
      ),
    ));
    await tester.pump();
    await openDrawer(tester, 'home');

    // His captain work is not in the customer drawer any more: the drawer is
    // the rider's, and the captain is one tap away in the sheet.
    expect(find.byKey(const ValueKey<String>('drawer-item-ride-requests')), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-switch-role')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-captain')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-captain')), findsNothing);
  });
}
