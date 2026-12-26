import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/core/theme/app_text_styles.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

import 'support/captain_drawer_harness.dart';
import 'support/navigation_harness.dart';

/// The drawer itself after the role block became one row.
///
/// His complaint: «قسم الأدوار شكله وحش وفيه صفوف كتير»، and «إعدادات» appearing
/// twice. What is asserted here is what he would check by opening the menu: one
/// role row, her own work where she works, and one settings entry.
void main() {
  setUp(() {
    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(state: KitchenOwnerState.none);
  });

  /// Every row of [prefix] whose label is exactly [label].
  Finder rowsLabelled(String label) => find.text(label);

  testWidgets('settings appears exactly once in the customer drawer',
      (WidgetTester tester) async {
    // Tall enough for the whole account section: the drawer gained «تقييماتي»
    // above it, and on an 800-high screen the last row is not built at all.
    tester.view.physicalSize = const Size(360, 1200);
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

    expect(rowsLabelled('الإعدادات'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-item-settings')), findsOneWidget);
  });

  testWidgets('settings appears exactly once in the captain drawer',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer container = captainDrawerContainer();
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
    await openCaptainDrawer(tester, 'dashboard');

    expect(rowsLabelled('الإعدادات'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-settings')), findsOneWidget);
  });

  testWidgets('the whole drawer fits at 360x800 without scrolling',
      (WidgetTester tester) async {
    // His size. With the role block down to one row the account group has to be
    // reachable without a scroll: the row under the fold is the row he cannot
    // see, which is the defect this change is meant to remove.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer container = captainDrawerContainer();
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
    await openCaptainDrawer(tester, 'dashboard');

    final double footerTop =
        tester.getTopLeft(find.byKey(const ValueKey<String>('drawer-item-language'))).dy;
    for (final String id in <String>[
      'dashboard',
      'ride_requests',
      'ship_requests',
      'earnings',
      'trips_history',
      'notifications',
      'settings',
    ]) {
      final Finder row = find.byKey(ValueKey<String>('captain-drawer-item-$id'));
      expect(row, findsOneWidget, reason: id);
      expect(tester.getBottomLeft(row).dy, lessThanOrEqualTo(footerTop), reason: id);
    }
  });

  testWidgets('a cook sees her kitchen panel and the storefront; a customer sees ordering only',
      (WidgetTester tester) async {
    // A cook's own work and the customer's door, side by side, because a cook
    // orders from other kitchens.
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(
      state: KitchenOwnerState.approved,
      kitchenId: 'kitchen-1',
      kitchenName: 'مطبخ',
    );

    await tester.pumpWidget(navigationApp(
      home: const HomeScreen(),
      user: const AppUser(
        id: 'cook-test',
        phone: '201000000022',
        name: 'هدى',
        role: UserRole.cook,
        roles: <UserRole>[UserRole.rider, UserRole.cook],
        roleSelected: true,
      ),
    ));
    await tester.pump();
    await openDrawer(tester, 'home');
    expect(find.byKey(const ValueKey<String>('drawer-item-cook-panel')), findsOneWidget);
    // Her drawer folds by group now and only «شغلي» starts open, so the
    // storefront row is one tap away rather than on the first frame. The row is
    // still there: open the group that holds it before asking for it.
    await tester.tap(find.byKey(const ValueKey<String>('drawer-group-services')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('drawer-item-kitchens')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(state: KitchenOwnerState.none);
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
    expect(find.byKey(const ValueKey<String>('drawer-item-cook-panel')), findsNothing);
    expect(find.byKey(const ValueKey<String>('drawer-item-kitchens')), findsOneWidget);
  });

  testWidgets('a two-line row has room for Arabic descenders',
      (WidgetTester tester) async {
    // The defect he photographed: «تبديل الدور» sheared flat across its width,
    // with «كابتن» cut underneath. Both lines are `maxLines: 1`, so a line box
    // tighter than the face clips the ink instead of growing the row. The row
    // height is the sum of two line boxes, and those heights are what this
    // pins: the label at 1.6 and the second line at 1.7 of their sizes.
    expect(AppTextStyles.label14().height, greaterThanOrEqualTo(1.6));
    expect(AppTextStyles.label14Strong().height, greaterThanOrEqualTo(1.6));
    expect(AppTextStyles.caption11Row().height, greaterThanOrEqualTo(1.7));
    expect(AppTextStyles.caption11RowStrong().height, greaterThanOrEqualTo(1.7));

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer container = captainDrawerContainer();
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
    await openCaptainDrawer(tester, 'dashboard');

    // Two lines, each with its own room: 14 × 1.6 + 12 × 1.7 is ~43 of text, so
    // a row that carries both cannot be shorter than that plus its padding.
    final Size row = tester.getSize(find.byKey(const ValueKey<String>('captain-drawer-item-switch-role')));
    expect(row.height, greaterThanOrEqualTo(56));
  });
}
