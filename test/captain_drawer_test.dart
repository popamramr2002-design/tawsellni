import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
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

/// A signed-in account, because the drawer's role rows are about the roles the
/// account holds: with nobody signed in there are no roles to show or invite.
AppUser signIn({
  UserRole role = UserRole.captain,
  List<UserRole> roles = const <UserRole>[UserRole.rider, UserRole.captain],
}) {
  const AppUser base = AppUser(
    id: 'captain-test',
    phone: '201000000000',
    name: 'عمرو',
    roleSelected: true,
  );
  final AppUser user = base.copyWith(role: role, roles: roles);
  DemoStore.instance.sessionUser = user;
  return user;
}

/// A container whose kitchen answer is known, so a kitchen row does not depend
/// on whatever the demo repository last answered in another test.
ProviderContainer captainWithKitchen(KitchenOwnerStatus status) {
  DemoKitchenRepository.ownerStatus = status;
  return captainDrawerContainer();
}

/// Opens the one role row: «تبديل الدور».
///
/// Every role fact the drawer used to show as its own row is in this sheet now,
/// so a test that asks "can she reach her application" asks it here.
Future<void> openRoleSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('captain-drawer-item-switch-role')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    DemoStore.instance.setActive(false);
    DemoKitchenRepository.ownerStatus =
        const KitchenOwnerStatus(state: KitchenOwnerState.none);
    signIn();
  });

  tearDown(() => DemoStore.instance.sessionUser = null);

  testWidgets('opens from a captain screen app bar', (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);

    expect(find.byKey(const ValueKey<String>('captain-drawer-btn-dashboard')), findsOneWidget);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.byType(CaptainDrawer), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('captain-drawer')), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('a captain who is also a cook can reach other kitchens',
      (WidgetTester tester) async {
    // His rule: a cook orders from other kitchens. Her own panel is a role row;
    // the storefront is not a role, so it is the one row the role rule cannot
    // give her.
    //
    // The account acts as the captain here on purpose: the menu a screen shows
    // comes from the role in force (`drawerOwnerFor`), so a cook acting as a
    // cook gets the customer's menu — where «أكل بيتي» is the storefront row
    // already. This test is about the captain's menu keeping the row for the
    // captain who also cooks.
    final ProviderContainer cook = captainDrawerContainer(
      user: const AppUser(
        id: 'cook-1',
        phone: '201000000022',
        role: UserRole.captain,
        roles: <UserRole>[UserRole.rider, UserRole.captain, UserRole.cook],
        name: 'هدى',
        roleSelected: true,
      ),
    );
    await pumpCaptain(tester, cook);
    await openCaptainDrawer(tester, 'dashboard');
    expect(
      find.byKey(const ValueKey<String>('captain-drawer-item-kitchens')),
      findsOneWidget,
    );
    await disposeCaptain(tester);
  });

  testWidgets('a captain who is not a cook is not offered the storefront',
      (WidgetTester tester) async {
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    expect(
      find.byKey(const ValueKey<String>('captain-drawer-item-kitchens')),
      findsNothing,
    );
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

    // Scoped to the drawer: the dashboard behind it carries the same state word
    // now that availability is a named state there too.
    expect(
      find.descendant(
        of: find.byType(CaptainDrawer),
        matching: find.text(testL10n.t('captainDashboardUnavailable')),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('captain-drawer-online')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(CaptainDrawer),
        matching: find.text(testL10n.t('captainDashboardAvailable')),
      ),
      findsOneWidget,
    );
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

  // ---- The role rule (lib/features/navigation/role_navigation.dart) ----
  //
  // «القائمة الجانبية المفروض تظهر بناءا على ادوار المستخدم» — a role he holds is
  // the work it opens, a role he does not hold is the invitation to take it, and
  // no role is both.

  testWidgets('a captain who owns a kitchen gets the kitchen panel, not an invitation',
      (WidgetTester tester) async {
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(
        state: KitchenOwnerState.approved,
        kitchenId: 'kitchen-umm-salma',
        kitchenName: 'أم سلمة',
      ),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    // Her complaint: a captain who owns a kitchen could not reach her panel
    // from the drawer. The drawer no longer lists roles; her panel is the
    // cook role she holds, so it is in the sheet as a role she can act as.
    await openRoleSheet(tester);
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('role-sheet-switch-cook')));
    await tester.pumpAndSettle();
    expect(find.text('marker-cook'), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('a captain with no kitchen is invited to open one',
      (WidgetTester tester) async {
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(state: KitchenOwnerState.none),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')));
    await tester.pumpAndSettle();
    // Her papers, then the form. `20270218` seeds a cook's national ID as
    // required, so this step asks for something real and the one-tap straight to
    // `/kitchens/apply` is no longer the honest route. The invitation still
    // leads somewhere; what changed is that it now leads through the papers the
    // database asks her for.
    expect(find.text('marker-role-activation'), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('a cook waiting for approval keeps a way back to her application',
      (WidgetTester tester) async {
    // A pending application is not work (the panel is not hers yet) and not an
    // invitation (she has already applied). It says what is happening and opens
    // the storefront, which draws her state. It is the one row that had to
    // survive the move into the sheet, so it is proven here.
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(state: KitchenOwnerState.pending),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-pending')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('kitchenOwnerPendingTitle')), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-pending')),
    );
    await tester.pumpAndSettle();
    expect(find.text('marker-kitchens'), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('an approved kitchen the operator has not linked yet is a state, not a panel',
      (WidgetTester tester) async {
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(state: KitchenOwnerState.approved),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-approved')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('kitchenApprovedUnlinkedTitle')), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('a rejected application says so and opens the storefront',
      (WidgetTester tester) async {
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(state: KitchenOwnerState.rejected),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-rejected')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('kitchenOwnerRejectedTitle')), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('a kitchen read that has not answered is not a «no»',
      (WidgetTester tester) async {
    // `unknown` is a read that failed or has not happened. Turning it into
    // "no kitchen" is how a real owner is invited to open the kitchen she has,
    // so the sheet shows neither row until the answer is known.
    final ProviderContainer container = captainDrawerContainer(
      kitchenRepository: _BrokenKitchens(),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);
    await disposeCaptain(tester);
  });

  testWidgets('a school driver sees the school line; anyone else is invited to become one',
      (WidgetTester tester) async {
    final ProviderContainer without = captainDrawerContainer(
      captainProfile: const CaptainProfile(userId: 'captain-test', name: 'كابتن'),
    );
    await pumpCaptain(tester, without);
    await openCaptainDrawer(tester, 'dashboard');
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-school_trips')), findsNothing);
    // The invitation is in the sheet; the work row above is not.
    await openRoleSheet(tester);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-add-become-school-driver')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('becomeSchoolDriver')), findsOneWidget);
    await disposeCaptain(tester);

    final ProviderContainer withSchool = captainDrawerContainer(
      captainProfile: const CaptainProfile(
        userId: 'captain-test',
        name: 'كابتن',
        schoolServiceEnabled: true,
      ),
    );
    await pumpCaptain(tester, withSchool);
    await openCaptainDrawer(tester, 'dashboard');
    // His own switch, on his own menu: a captain who drives a line keeps the
    // row in his trips group instead of an invitation in the sheet.
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-school_trips')), findsOneWidget);
    await openRoleSheet(tester);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-add-become-school-driver')),
      findsNothing,
    );
    await disposeCaptain(tester);
  });

  testWidgets('a role he holds is work and never also an invitation',
      (WidgetTester tester) async {
    // A captain holds the captain role: no «كن كابتن», and no captain work row
    // either, because this drawer is already the captain's work.
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');

    expect(find.text(testL10n.t('becomeCaptain')), findsNothing);
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-become-captain')), findsNothing);
    expect(find.byKey(const ValueKey<String>('captain-drawer-item-ride_requests')), findsOneWidget);

    // The delivery-agent role is not held, so it is an invitation under
    // «أضف دور» and not a switch: one row for the role, never both.
    await openRoleSheet(tester);
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-deliveryAgent')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('role-sheet-add-become-delivery-agent')),
      findsOneWidget,
    );
    await disposeCaptain(tester);
  });

  testWidgets('the role row is whole above the footer at rest at 360x800',
      (WidgetTester tester) async {
    // The size he holds the phone at. The role rows were the last children of
    // the scrolling list, so at rest the bottom one was cut in half by the
    // footer — the row that leaves this drawer was the row he could not see.
    // They are pinned above the footer now, and this is the assertion that says
    // so: every role row ends at or above the language row.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(
        state: KitchenOwnerState.approved,
        kitchenId: 'kitchen-umm-salma',
        kitchenName: 'أم سلمة',
      ),
    );
    await tester.pumpWidget(captainDrawerApp(const CaptainDashboardScreen(), container));
    await tester.pump();
    await tester.pumpAndSettle();
    await openCaptainDrawer(tester, 'dashboard');

    final double footerTop =
        tester.getTopLeft(find.byKey(const ValueKey<String>('drawer-item-language'))).dy;
    // One row now: the whole role block. Everything it used to list is in the
    // sheet behind it.
    for (final String id in <String>[
      'switch-role',
    ]) {
      final Finder row = find.byKey(ValueKey<String>('captain-drawer-item-$id'));
      expect(row, findsOneWidget, reason: id);
      expect(
        tester.getBottomLeft(row).dy,
        lessThanOrEqualTo(footerTop),
        reason: '$id is cut by the footer at rest',
      );
    }
    await disposeCaptain(tester);
  });


  testWidgets('«أضف دور» opens the documents screen for a role that declares documents',
      (WidgetTester tester) async {
    // The seam between the two pieces: a role with documents to show opens
    // «مستنداتي» with that role as its subject, not the bare registration flow.
    // The flow itself is not lost — it travels as the screen's `next`.
    final ProviderContainer container = captainDrawerContainer();
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('role-sheet-add-become-delivery-agent')),
    );
    await tester.pumpAndSettle();
    expect(find.text('marker-role-activation'), findsOneWidget);
    await disposeCaptain(tester);
  });

  testWidgets('«أضف دور» for a cook asks for her papers, then her form',
      (WidgetTester tester) async {
    // This test used to say the opposite, and it was right while it did: a
    // kitchen application asked for no documents, so a documents screen in front
    // of «كن طبّاخ» was a step that asked nothing. `20270218` seeds a cook's
    // national ID as required and `d62c5da` put that list on the screen, so the
    // step now asks for the paper the database will hold her approval for. The
    // test keeps its subject — the row leads somewhere in one tap — and asserts
    // where it leads now.
    final ProviderContainer container = captainWithKitchen(
      const KitchenOwnerStatus(state: KitchenOwnerState.none),
    );
    await pumpCaptain(tester, container);
    await openCaptainDrawer(tester, 'dashboard');
    await openRoleSheet(tester);

    await tester.tap(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')));
    await tester.pumpAndSettle();
    expect(find.text('marker-role-activation'), findsOneWidget);
    await disposeCaptain(tester);
  });
}

/// A kitchen repository whose owner read fails, for the `unknown` state.
class _BrokenKitchens extends DemoKitchenRepository {
  @override
  Future<KitchenOwnerStatus> myKitchenStatus() async =>
      throw const KitchenException('offline');
}
