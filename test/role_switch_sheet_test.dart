import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/data/auth_repository.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/navigation/widgets/role_switch_sheet.dart';

import 'support/captain_drawer_harness.dart';

/// The «تبديل الدور» sheet: the roles the account holds, the applications in
/// flight, and «أضف دور».
///
/// His words: «بدل ما الأدوار تاخد القائمة كلها، خليها زرار واحد اسمه تبديل الدور،
/// ولما تدوس عليه تفتح شاشة فيها الأدوار اللي عندي وتسجيل أدوار جديدة».
///
/// The sheet is pumped on its own here: what it lists is the question, and a
/// drawer around it would only add the animation the drawer tests already cover.

/// Records the RPC the sheet calls, so "the switch really happened" is asserted
/// on the call and not on a repainted label.
class _RecordingAuthRepository extends AuthRepository {
  _RecordingAuthRepository(this.user) : super(client: null, demo: true);

  final AppUser user;
  final List<UserRole> switched = <UserRole>[];

  @override
  Future<AppUser> switchActiveRole(UserRole role) async {
    switched.add(role);
    return user.copyWith(role: role);
  }
}

/// Pumps the sheet over a container whose account and kitchen answer are fixed.
Future<_RecordingAuthRepository> pumpSheet(
  WidgetTester tester, {
  required AppUser user,
  UserRole current = UserRole.captain,
  KitchenOwnerStatus kitchen = const KitchenOwnerStatus(state: KitchenOwnerState.none),
}) async {
  DemoKitchenRepository.ownerStatus = kitchen;
  final _RecordingAuthRepository auth = _RecordingAuthRepository(user);
  final ProviderContainer container = captainDrawerContainer(user: user);
  container.dispose();
  final ProviderContainer scope = ProviderContainer(
    overrides: <Override>[
      currentUserProvider.overrideWithValue(user),
      authRepositoryProvider.overrideWithValue(auth),
      kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
    ],
  );
  addTearDown(scope.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: scope,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: RoleSwitchSheet(current: current)),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
  return auth;
}

const AppUser _captain = AppUser(
  id: 'captain-1',
  phone: '201000000011',
  role: UserRole.captain,
  roles: <UserRole>[UserRole.rider, UserRole.captain],
  name: 'كريم',
  roleSelected: true,
);

void main() {
  setUp(() {
    DemoKitchenRepository.ownerStatus = const KitchenOwnerStatus(state: KitchenOwnerState.none);
  });

  testWidgets('the role in force is marked, and the roles he holds are the switch list',
      (WidgetTester tester) async {
    await pumpSheet(tester, user: _captain);

    expect(find.byKey(const ValueKey<String>('role-sheet')), findsOneWidget);
    expect(find.text(testL10n.t('drawerSwitchRole')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-current')), findsOneWidget);
    // The current row names the role, and it is the captain's.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('role-sheet-current')),
        matching: find.text(testL10n.t('roleLabel_captain')),
      ),
      findsOneWidget,
    );
    // Rider is held and not in force: it is a switch, not an invitation.
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-rider')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-rider')), findsNothing);
  });

  testWidgets('tapping a held role switches the account and closes with that role',
      (WidgetTester tester) async {
    final _RecordingAuthRepository auth = await pumpSheet(tester, user: _captain);

    await tester.tap(find.byKey(const ValueKey<String>('role-sheet-switch-rider')));
    await tester.pumpAndSettle();

    expect(auth.switched, <UserRole>[UserRole.rider]);
  });

  testWidgets('a role the account does not hold appears only under «أضف دور»',
      (WidgetTester tester) async {
    await pumpSheet(tester, user: _captain);

    // He holds captain and rider; he does not hold delivery agent or a kitchen.
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-deliveryAgent')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-delivery-agent')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsOneWidget);
    expect(find.text(testL10n.t('drawerAddRole')), findsOneWidget);
  });

  testWidgets('a kitchen waiting for review is neither a switch nor an invitation',
      (WidgetTester tester) async {
    await pumpSheet(
      tester,
      user: _captain,
      kitchen: const KitchenOwnerStatus(state: KitchenOwnerState.pending),
    );

    // The way back to her own application, and nothing that asks her to apply
    // again or offers her a panel that is not hers yet.
    expect(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-pending')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('kitchenOwnerPendingTitle')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);
    expect(find.byKey(const ValueKey<String>('role-sheet-switch-cook')), findsNothing);
  });

  testWidgets('a rejected application keeps its way back too', (WidgetTester tester) async {
    await pumpSheet(
      tester,
      user: _captain,
      kitchen: const KitchenOwnerStatus(state: KitchenOwnerState.rejected),
    );

    expect(
      find.byKey(const ValueKey<String>('role-sheet-application-cook-application-rejected')),
      findsOneWidget,
    );
    expect(find.text(testL10n.t('kitchenOwnerRejectedTitle')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('role-sheet-add-become-cook')), findsNothing);
  });

  testWidgets('the documents screen keeps its door in the sheet', (WidgetTester tester) async {
    await pumpSheet(tester, user: _captain);

    expect(find.byKey(const ValueKey<String>('role-sheet-activation')), findsOneWidget);
    expect(find.text(testL10n.t('drawerRoleActivation')), findsOneWidget);
  });

  testWidgets('every row is at least 44 tall', (WidgetTester tester) async {
    await pumpSheet(tester, user: _captain);

    for (final String key in <String>[
      'role-sheet-current',
      'role-sheet-switch-rider',
      'role-sheet-add-become-cook',
      'role-sheet-activation',
    ]) {
      final Size size = tester.getSize(find.byKey(ValueKey<String>(key)));
      expect(size.height, greaterThanOrEqualTo(44), reason: key);
    }
  });
}
