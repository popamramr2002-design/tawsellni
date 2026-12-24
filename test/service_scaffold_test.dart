import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/navigation/widgets/service_drawer.dart';
import 'package:tawsellni/features/navigation/widgets/service_scaffold.dart';

import 'support/navigation_harness.dart';

/// Part I — every service screen gets the same app bar and the same drawer.
void main() {
  testWidgets('shows the title and its own drawer button', (WidgetTester tester) async {
    await tester.pumpWidget(
      navigationApp(
        home: const ServiceScaffold(
          serviceId: 'wallet',
          title: 'المحفظة',
          body: Text('wallet-body'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('المحفظة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-btn-wallet')), findsOneWidget);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
  });

  testWidgets('a captain gets the captain drawer and its button key',
      (WidgetTester tester) async {
    // The menu comes from the role in force, not from the screen: this is a
    // captain's dashboard for a captain, and the key names the menu behind it.
    await tester.pumpWidget(
      navigationApp(
        home: const ServiceScaffold(
          serviceId: 'dashboard',
          isCaptain: true,
          title: 'لوحة التحكم',
          body: Text('captain-body'),
        ),
        user: const AppUser(
          id: 'captain-test',
          phone: '201000000011',
          role: UserRole.captain,
          roles: <UserRole>[UserRole.rider, UserRole.captain],
          name: 'كريم',
          roleSelected: true,
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('captain-drawer-btn-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-btn-dashboard')), findsNothing);
  });

  testWidgets('a courier gets the courier drawer, not the customer menu',
      (WidgetTester tester) async {
    // The defect he reported: he switched to مندوب, landed on his own board, and
    // the menu was the rider's. The board is a plain service screen - it declares
    // no menu - and the role is what makes it his.
    await tester.pumpWidget(
      navigationApp(
        home: const ServiceScaffold(
          serviceId: 'delivery_agent_work',
          title: 'شغلي',
          body: Text('courier-body'),
        ),
        user: const AppUser(
          id: 'courier-test',
          phone: '201000000099',
          role: UserRole.deliveryAgent,
          roles: <UserRole>[UserRole.rider, UserRole.deliveryAgent],
          name: 'منصور',
          roleSelected: true,
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('delivery-agent-drawer-btn-delivery_agent_work')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('drawer-btn-delivery_agent_work')), findsNothing);
  });

  testWidgets('opens the shared drawer', (WidgetTester tester) async {
    await tester.pumpWidget(
      navigationApp(
        home: const ServiceScaffold(
          serviceId: 'settings',
          title: 'الإعدادات',
          body: Text('settings-body'),
        ),
      ),
    );
    await tester.pump();

    await openDrawer(tester, 'settings');

    expect(find.byType(ServiceDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('service-drawer')), findsOneWidget);
  });
}
