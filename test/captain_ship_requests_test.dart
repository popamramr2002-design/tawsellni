import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ship_requests_screen.dart';
import 'package:tawsellni/features/navigation/widgets/captain_drawer.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// Part J (J2.3) — shipping alone on its own screen.
void main() {
  Future<void> pump(WidgetTester tester, ProviderContainer container) async {
    useTallCaptainScreen(tester, height: 2000);
    await tester.pumpWidget(captainDrawerApp(const CaptainShipRequestsScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('says there is no shipment feed instead of faking one',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pump(tester, container);

    expect(find.text(testL10n.t('captain_ship_empty')), findsOneWidget);
    expect(find.text(testL10n.t('captain_ship_empty_hint')), findsOneWidget);
  });

  testWidgets('the three filters are selectable', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pump(tester, container);

    ChoiceChip chip(String id) =>
        tester.widget<ChoiceChip>(find.byKey(ValueKey<String>('captain-ship-filter-$id')));

    expect(chip('pending').selected, isTrue);
    await tester.tap(find.byKey(const ValueKey<String>('captain-ship-filter-assigned')));
    await tester.pumpAndSettle();
    expect(chip('assigned').selected, isTrue);
    expect(chip('pending').selected, isFalse);
  });

  testWidgets('carries the captain drawer, not the rider one',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pump(tester, container);

    await openCaptainDrawer(tester, 'ship_requests');

    expect(find.byType(CaptainDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-ship_requests')), findsOneWidget);
  });
}
