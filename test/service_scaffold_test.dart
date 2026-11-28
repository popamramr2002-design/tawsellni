import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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

  testWidgets('isCaptain switches to the captain drawer and its button key',
      (WidgetTester tester) async {
    // The captain scaffold needs its own providers (profile, availability), so
    // this one assertion is a plain widget check on the button key.
    await tester.pumpWidget(
      navigationApp(
        home: const ServiceScaffold(
          serviceId: 'dashboard',
          isCaptain: true,
          title: 'لوحة التحكم',
          body: Text('captain-body'),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('captain-drawer-btn-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('drawer-btn-dashboard')), findsNothing);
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
