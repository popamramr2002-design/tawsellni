import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/navigation/widgets/captain_drawer.dart';

import 'support/captain_drawer_harness.dart';
import 'support/captain_harness.dart';

/// Part J (J2) — the captain drawer: three groups, the availability switch and a
/// logout that always asks.
Future<void> pumpCaptain(WidgetTester tester, ProviderContainer container) async {
  useTallCaptainScreen(tester, height: 2400);
  await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
  await tester.pump();
  await tester.pumpAndSettle();
}

Future<void> disposeCaptain(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUp(() => DemoStore.instance.setActive(false));

  testWidgets('opens from a captain screen app bar', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-drawer-btn-dashboard')), findsOneWidget);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.byType(CaptainDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-drawer')), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('lists the seven active destinations under three headings',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    for (final String id in <String>[
      'dashboard',
      'ride_requests',
      'ship_requests',
      'earnings',
      'trips_history',
      'notifications',
      'settings',
    ]) {
      expect(
        find.byKey(ValueKey<String>('captain-drawer-item-$id')),
        findsOneWidget,
        reason: id,
      );
    }
    for (final String section in <String>[
      'captain_drawer_main',
      'captain_drawer_trips',
      'captain_drawer_account',
    ]) {
      expect(find.text(testL10n.t(section)), findsOneWidget, reason: section);
    }
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-school_trips')), findsNothing);
    await disposeCaptain(tester);
  });

  testWidgets('school trips appear only after the captain activates the service',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer(
      captainProfile: const CaptainProfile(
        userId: 'captain-test',
        name: 'كابتن',
        schoolServiceEnabled: true,
      ),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.byKey(const ValueKey<String>('captain-drawer-item-school_trips')), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('never lists the rider-only handyman service', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.byKey(const ValueKey<String>('captain-drawer-item-handyman')), findsNothing);
    expect(CaptainDrawer.all.map((CaptainDrawerEntry entry) => entry.id), isNot(contains('handyman')));
    expect(find.text(testL10n.t('drawer_handyman')), findsNothing);
    await disposeCaptain(tester);
  });

  testWidgets('the header switch turns availability on', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.text(testL10n.t('captain_drawer_offline')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('captain-drawer-online')));
    await tester.pumpAndSettle();

    expect(find.text(testL10n.t('captain_drawer_online')), findsOneWidget);
    expect(DemoStore.instance.captain.active, isTrue);
    await disposeCaptain(tester);
  });

  testWidgets('logout asks before signing out', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    await tester.tap(find.byKey(const ValueKey<String>('drawer-item-logout')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('drawer-logout-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('drawer-logout-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('drawer-logout-confirm')), findsNothing);
    await disposeCaptain(tester);
  });

  testWidgets('a row opens its destination and closes the drawer',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    await tester.tap(find.byKey(const ValueKey<String>('captain-drawer-item-earnings')));
    await tester.pumpAndSettle();

    expect(find.text('marker-earnings'), findsOneWidget);
    expect(find.byType(CaptainDrawer), findsNothing);
    await disposeCaptain(tester);
  });
}
