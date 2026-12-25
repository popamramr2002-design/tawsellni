import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/home/presentation/home_screen.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';
import 'support/navigation_harness.dart';

/// Part J — drawer out, screen in, Back returns, and no bottom bar anywhere.
void main() {
  testWidgets('drawer → screen → back returns to the dashboard',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    useTallCaptainScreen(tester, height: 2400);
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();

    await openCaptainDrawer(tester, 'dashboard');
    await tester.tap(find.byKey(const ValueKey<String>('captain-drawer-item-trips_history')));
    await tester.pumpAndSettle();
    expect(find.text('marker-trips-history'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>(CaptainDashboardScreen.screenKey)),
      findsOneWidget,
    );
  });

  // The role-level six-tab bar is gone. The captain dashboard now carries its
  // own three tabs by request, so the guard is about the *role* navigation: a
  // bar that belongs to the shell, not one a screen owns.
  testWidgets('no role carries a bottom navigation bar of its own',
      (WidgetTester tester) async {
    final ProviderContainer captain = captainDrawerContainer();
    useTallCaptainScreen(tester, height: 2400);
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), captain));
    await tester.pump();
    await tester.pumpAndSettle();
    // The dashboard's own tabs are labelled by the dashboard, not by the role.
    expect(
      find.byKey(const ValueKey<String>('dashboard-tabs')),
      findsOneWidget,
    );
    expect(find.byType(NavigationDestination), findsNWidgets(3));

    await tester.pumpWidget(navigationApp(home: const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(BottomNavigationBar), findsNothing);
  });
}
