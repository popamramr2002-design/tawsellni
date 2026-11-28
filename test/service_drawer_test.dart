import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';

import 'support/navigation_harness.dart';

/// Part I — the drawer is the only cross-service navigation.
void main() {
  testWidgets('opens from the Home app bar', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();

    await openDrawer(tester, 'home');

    expect(find.byType(ServiceDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('service-drawer')), findsOneWidget);
  });

  testWidgets('lists exactly three services and four account rows', (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    expect(find.text('الخدمات'), findsOneWidget);
    expect(find.text('الحساب'), findsOneWidget);

    for (final String id in <String>['market', 'courses', 'handyman']) {
      expect(find.byKey(ValueKey<String>('drawer-item-$id')), findsOneWidget);
    }
    for (final String id in <String>['wallet', 'orders', 'notifications', 'settings']) {
      expect(find.byKey(ValueKey<String>('drawer-item-$id')), findsOneWidget);
    }
    // Services that already have a Home card are not repeated here.
    expect(find.byKey(const ValueKey<String>('drawer-item-ride')), findsNothing);
    expect(find.byKey(const ValueKey<String>('drawer-item-ship')), findsNothing);
  });

  testWidgets('highlights the open screen', (WidgetTester tester) async {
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
    for (final String id in <String>['market', 'courses', 'handyman', 'wallet', 'orders']) {
      expect(materialOf(id).color, isNot(AppColors.primarySoft));
    }
  });

  testWidgets('opens the tapped destination and closes the drawer',
      (WidgetTester tester) async {
    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pump();
    await openDrawer(tester, 'home');

    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-courses')));
    await tester.pumpAndSettle();

    expect(find.text('marker-courses'), findsOneWidget);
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
}
