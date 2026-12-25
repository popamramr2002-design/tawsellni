import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/feature_flags.dart';
import '../../core/router/routes.dart';
import '../auth/domain/entities/app_user.dart';
import '../captain/presentation/providers/captain_providers.dart';
import '../kitchens/domain/entities/kitchen_models.dart';
import '../kitchens/providers/kitchen_providers.dart';

/// The rule both side menus follow, in one place.
///
/// The user asked for it in his own words: «القائمة الجانبية المفروض تظهر بناءا
/// على ادوار المستخدم يعنى هناك المستخدم مش مندوب توصيل يبقى تبويب مندوب توصيل
/// مش يظهرله ويظهر له تحت كن كابتن او مندوب».
///
/// Stated once, here:
///
///   1. **A role the user holds shows its work.** The row opens the screen that
///      role works on. If the role is not the one they are acting in, the row
///      makes it active first, so the destination is really theirs to open.
///   2. **A role the user does not hold shows an invitation** — «كن كابتن»,
///      «كن مندوب توصيل», «كن سائق مدرسة», «كن طبّاخ».
///   3. **Exactly one of the two per role.** Never both, never neither. A
///      drawer's own groups are the work of the role it belongs to, so that role
///      is left out here: its work is already on screen above this list.
///
/// `CaptainDrawer` and `ServiceDrawer` both call [roleRows] and render what it
/// returns; neither decides for itself whether a row is work or an invitation.
enum RoleRowKind {
  work,
  invitation,

  /// A kitchen she has applied for and does not have yet. It is not work — the
  /// panel is not hers until the operator links the kitchen — and it is not an
  /// invitation, because she has already applied. It is the way back to her own
  /// application, which she must never lose.
  application,
}

/// One row a side menu shows for a role: the work it opens, or the invitation
/// to take it.
@immutable
class RoleRow {
  const RoleRow({
    required this.id,
    required this.kind,
    required this.role,
    required this.icon,
    required this.labelKey,
    required this.location,
    this.activates,
  });

  /// Stable row id: `switch-to-rider`, `school_trips`, `become-captain`, …
  final String id;
  final RoleRowKind kind;

  /// The role this row is about. `UserRole.captain` also covers the school
  /// service, which is a captain's service and not an account of its own.
  final UserRole role;
  final IconData icon;

  /// ARB key, never a literal: the drawer is on every screen of the app.
  final String labelKey;
  final String location;

  /// The role to make active before opening [location]; null when the
  /// destination is open to the user as they stand.
  final UserRole? activates;

  bool get isWork => kind == RoleRowKind.work;
}

/// The facts the rule needs that are not on [AppUser].
///
/// A kitchen is a row in the database and the school service is a switch on a
/// captain's profile, so neither is part of the account. Reading them here
/// rather than in each drawer is what keeps the two drawers from disagreeing.
@immutable
class RoleFacts {
  const RoleFacts({
    this.kitchenState,
    this.kitchenLinked = false,
    this.schoolServiceOn = false,
    this.schoolServiceExists = true,
  });

  /// Her kitchen's state, or null when the read has not happened or failed.
  ///
  /// Three states, not two, and the third one matters: `unknown` is not "no".
  /// Turning a failed read into "no kitchen" is how a real owner is shown an
  /// invitation to the kitchen she already has.
  final KitchenOwnerState? kitchenState;

  /// True only when the answer is `approved` *and* a kitchen is attached to it.
  /// `hasKitchen` is what the route guard reads, so this is the only case in
  /// which the panel's door actually opens for her.
  final bool kitchenLinked;

  /// The captain's school-transport switch (`captain_profiles`).
  final bool schoolServiceOn;

  /// Whether the app offers school transport at all. While it is off the app
  /// does not invite anybody to drive a school line.
  final bool schoolServiceExists;

  /// Reads the facts from the providers, once, for both drawers.
  factory RoleFacts.watch(WidgetRef ref, {required AppUser? user}) {
    final bool captain = user?.hasRole(UserRole.captain) ?? false;
    final AsyncValue<KitchenOwnerStatus> kitchen = ref.watch(kitchenOwnerStatusProvider);
    final KitchenOwnerStatus? status = kitchen.valueOrNull;
    return RoleFacts(
      kitchenState: status?.state,
      kitchenLinked: status?.hasKitchen ?? false,
      // A captain's profile is only read for someone who holds the role: a
      // rider opening the menu should not fire a captain query to learn that
      // they are not a captain.
      schoolServiceOn: captain
          ? (ref.watch(captainProfileProvider).valueOrNull?.schoolServiceEnabled ?? false)
          : false,
      schoolServiceExists: FeatureFlags.schoolCaptainEnabled,
    );
  }
}

/// Every role row the drawer for [servedRole] must show, work first and
/// invitations last, so the invitations sit together at the bottom of the menu
/// the way the user described them.
///
/// A signed-out user holds nothing and there is nobody to invite, so the list
/// is empty and the drawer looks exactly as it did.
List<RoleRow> roleRows({
  required AppUser? user,
  required RoleFacts facts,
  required UserRole servedRole,
}) {
  if (user == null) return const <RoleRow>[];
  final List<RoleRow> work = <RoleRow>[];
  final List<RoleRow> applications = <RoleRow>[];
  final List<RoleRow> invitations = <RoleRow>[];

  // rider — the base account. It has work (book a ride) and no invitation:
  // there is no "become a rider", everybody already is one.
  if (servedRole != UserRole.rider && user.hasRole(UserRole.rider)) {
    work.add(
      const RoleRow(
        id: 'switch-to-rider',
        kind: RoleRowKind.work,
        role: UserRole.rider,
        icon: Icons.person_rounded,
        labelKey: 'switchToRider',
        location: AppRoutes.riderShellHome,
        activates: UserRole.rider,
      ),
    );
  }

  // captain — the two request boards the user named as a captain's work.
  if (servedRole != UserRole.captain) {
    if (user.hasRole(UserRole.captain)) {
      work.addAll(const <RoleRow>[
        RoleRow(
          id: 'ride-requests',
          kind: RoleRowKind.work,
          role: UserRole.captain,
          icon: Icons.local_taxi_rounded,
          labelKey: 'captain_drawer_ride_requests',
          location: AppRoutes.captainRideRequests,
          activates: UserRole.captain,
        ),
        RoleRow(
          id: 'ship-requests',
          kind: RoleRowKind.work,
          role: UserRole.captain,
          icon: Icons.local_shipping_rounded,
          labelKey: 'captain_drawer_ship_requests',
          location: AppRoutes.captainShipRequests,
          activates: UserRole.captain,
        ),
      ]);
    } else {
      invitations.add(
        const RoleRow(
          id: 'become-captain',
          kind: RoleRowKind.invitation,
          role: UserRole.captain,
          icon: Icons.local_taxi_rounded,
          labelKey: 'becomeCaptain',
          // The captain's documents and vehicle: the flow that actually makes
          // the role usable, not a dead end.
          location: AppRoutes.onboarding,
        ),
      );
    }
  }

  // delivery agent — a role of its own. Its work screen is the delivery-agent
  // tab the app already opens for the role.
  if (user.hasRole(UserRole.deliveryAgent)) {
    work.add(
      const RoleRow(
        id: 'delivery-agent',
        kind: RoleRowKind.work,
        role: UserRole.deliveryAgent,
        icon: Icons.delivery_dining_rounded,
        labelKey: 'deliveryAgentTitle',
        location: AppRoutes.deliveryAgent,
      ),
    );
  } else {
    invitations.add(
      const RoleRow(
        id: 'become-delivery-agent',
        kind: RoleRowKind.invitation,
        role: UserRole.deliveryAgent,
        icon: Icons.delivery_dining_rounded,
        labelKey: 'becomeDeliveryAgent',
        // The account-type picker, which hands over to the activation gate for
        // the documents the role needs.
        location: AppRoutes.role,
      ),
    );
  }

  // school driver — a captain's service, not an account. Only a captain can
  // hold it, so only a captain is shown it either way.
  //
  // The two flags answer two different questions and are not interchangeable:
  // the WORK row follows the captain's own switch (`schoolServiceEnabled`), so
  // a captain who turned the service on keeps the row whatever the app-wide
  // flag says; the INVITATION follows `schoolServiceExists`, because inviting
  // somebody to a service the app does not offer is the wrong half of the rule.
  if (user.hasRole(UserRole.captain)) {
    if (facts.schoolServiceOn) {
      work.add(
        RoleRow(
          id: 'school_trips',
          kind: RoleRowKind.work,
          role: UserRole.captain,
          icon: Icons.directions_bus_rounded,
          labelKey: 'captain_drawer_school_trips',
          location: AppRoutes.captainSchoolTrips,
          activates: servedRole == UserRole.captain ? null : UserRole.captain,
        ),
      );
    } else if (facts.schoolServiceExists) {
      invitations.add(
        const RoleRow(
          id: 'become-school-driver',
          kind: RoleRowKind.invitation,
          role: UserRole.captain,
          icon: Icons.directions_bus_rounded,
          labelKey: 'becomeSchoolDriver',
          // The school switch lives on the captain's profile, so that is where
          // the invitation goes rather than to a screen that would be empty.
          location: AppRoutes.captainProfile,
        ),
      );
    }
  }

  // cook — a kitchen is a row in the database, so holding the role and owning
  // the kitchen are both "she has one". Everything between "she has applied"
  // and "she has one" gets a row back to her application: a woman waiting for
  // approval must never be shown the invitation to apply again, and must never
  // be left with no way back to what she sent.
  final KitchenOwnerState? kitchen = facts.kitchenState;
  final bool hasKitchen = user.hasRole(UserRole.cook) ||
      (kitchen == KitchenOwnerState.approved && facts.kitchenLinked);
  if (hasKitchen) {
    work.add(
      const RoleRow(
        id: 'cook-panel',
        kind: RoleRowKind.work,
        role: UserRole.cook,
        icon: Icons.soup_kitchen_rounded,
        labelKey: 'cookPanelEntry',
        location: AppRoutes.cook,
      ),
    );
  } else if (kitchen == KitchenOwnerState.pending) {
    applications.add(
      const RoleRow(
        id: 'cook-application-pending',
        kind: RoleRowKind.application,
        role: UserRole.cook,
        icon: Icons.hourglass_top_rounded,
        labelKey: 'kitchenOwnerPendingTitle',
        location: AppRoutes.kitchens,
      ),
    );
  } else if (kitchen == KitchenOwnerState.approved) {
    // Approved, but the operator has not linked the kitchen to her yet, so the
    // panel's door is still shut (`hasKitchen` is false). The storefront draws
    // exactly this state, so that is where the row goes.
    applications.add(
      const RoleRow(
        id: 'cook-application-approved',
        kind: RoleRowKind.application,
        role: UserRole.cook,
        icon: Icons.hourglass_top_rounded,
        labelKey: 'kitchenApprovedUnlinkedTitle',
        location: AppRoutes.kitchens,
      ),
    );
  } else if (kitchen == KitchenOwnerState.rejected) {
    applications.add(
      const RoleRow(
        id: 'cook-application-rejected',
        kind: RoleRowKind.application,
        role: UserRole.cook,
        icon: Icons.report_gmailerrorred_rounded,
        labelKey: 'kitchenOwnerRejectedTitle',
        location: AppRoutes.kitchens,
      ),
    );
  } else if (kitchen == KitchenOwnerState.none) {
    invitations.add(
      const RoleRow(
        id: 'become-cook',
        kind: RoleRowKind.invitation,
        role: UserRole.cook,
        icon: Icons.soup_kitchen_rounded,
        labelKey: 'becomeCook',
        location: AppRoutes.kitchensApply,
      ),
    );
  }

  return <RoleRow>[...work, ...applications, ...invitations];
}

/// Whose side menu a screen shows.
///
/// This used to be decided by the screen itself — `ServiceScaffold(isCaptain:
/// true)` for a captain's screens, and nothing at all for everything else,
/// which meant "customer". That default is how the courier's own board ended up
/// opening the customer's menu: `/delivery-agent/work` said nothing, so the
/// drawer was the rider's, and the role he had just switched to had no menu of
/// its own to be shown. His words: «غيرت الدور الى مندوب لم يتم تحديث القائمة
/// الجانبية وظهرت قائمة التى تظهر للراكب».
///
/// The role in force decides it now, in one place. It is the same value the
/// «تبديل الدور» row names and the same one the sheet writes, so the frame that
/// shows the new role in that row is the frame that shows the new role's menu:
/// there is nothing left for a switch to leave behind.
enum DrawerOwner { customer, captain, deliveryAgent }

/// The menu a role works from.
///
/// A role with no menu of its own — a cook, an artisan, a guardian, a rider, a
/// visitor — works from the customer's, which is the app's front door. The two
/// that have one are the two whose screens are a day's work: the captain's
/// boards and the courier's.
DrawerOwner drawerOwnerFor(UserRole? role) => switch (role) {
      UserRole.captain => DrawerOwner.captain,
      UserRole.deliveryAgent => DrawerOwner.deliveryAgent,
      _ => DrawerOwner.customer,
    };

/// Where a role lands once it is the one being acted as.
///
/// One place, because two screens ask: the sheet after a successful switch, and
/// the activation gate's own "continue". A role with no landing screen would be
/// a switch into nothing, so every role [UserRole] declares has one.
String roleLanding(UserRole role) => switch (role) {
      UserRole.rider => AppRoutes.home,
      UserRole.captain => AppRoutes.captainHome,
      UserRole.artisan => AppRoutes.handyman,
      UserRole.guardian => AppRoutes.school,
      UserRole.deliveryAgent => AppRoutes.deliveryAgentWork,
      UserRole.cook => AppRoutes.cook,
      // A merchant's own shop surface is not built yet. Until it is, the role
      // lands on its documents rather than on the customer's storefront: a role
      // that opens someone else's surface is worse than one that opens none.
      UserRole.merchant => AppRoutes.roleActivation,
      UserRole.admin => AppRoutes.adminDashboard,
    };

/// The flow that registers a role the account does not hold yet.
///
/// One place, because two screens hand over to it: the documents screen's
/// «كمّل تسجيل الدور», and the sheet's «أضف دور» when a role has no document
/// set of its own to show first.
String roleRegistration(UserRole role) => switch (role) {
      UserRole.rider => AppRoutes.riderRegistration,
      UserRole.captain => AppRoutes.captainRegistration,
      UserRole.artisan => AppRoutes.handyman,
      UserRole.guardian => AppRoutes.school,
      UserRole.deliveryAgent => AppRoutes.role,
      UserRole.cook => AppRoutes.kitchensApply,
      UserRole.merchant => AppRoutes.roleActivation,
      UserRole.admin => AppRoutes.roleActivation,
    };

/// The icon a role wears everywhere it is named: the sheet, the drawer row.
IconData roleIcon(UserRole role) => switch (role) {
      UserRole.rider => Icons.person_rounded,
      UserRole.captain => Icons.local_taxi_rounded,
      UserRole.artisan => Icons.handyman_rounded,
      UserRole.guardian => Icons.child_care_rounded,
      UserRole.deliveryAgent => Icons.delivery_dining_rounded,
      UserRole.cook => Icons.soup_kitchen_rounded,
      UserRole.merchant => Icons.storefront_rounded,
      UserRole.admin => Icons.admin_panel_settings_rounded,
    };

/// `roleLabel_<name>` in the ARB, so a role is named in one place.
String roleLabelKey(UserRole role) => 'roleLabel_${role.name}';

/// One row of the sheet's held-roles list.
@immutable
class RoleSwitchEntry {
  const RoleSwitchEntry({
    required this.role,
    required this.current,
    required this.icon,
    required this.labelKey,
    required this.location,
  });

  final UserRole role;

  /// True for the role the app is acting as right now.
  final bool current;
  final IconData icon;
  final String labelKey;

  /// Where tapping it lands once it is active.
  final String location;
}

/// What the «تبديل الدور» sheet shows, derived once so the two drawers cannot
/// disagree about it.
@immutable
class RoleSwitcher {
  const RoleSwitcher({
    required this.held,
    required this.applications,
    required this.invitations,
  });

  /// Every role the account holds, the current one first.
  final List<RoleSwitchEntry> held;

  /// Roles applied for and not held yet (kitchen pending / rejected / approved
  /// but not linked). Not switchable — the database refuses an unapproved role
  /// — and not invitations either, because the application is already in.
  final List<RoleRow> applications;

  /// Roles the account does not hold: «أضف دور».
  final List<RoleRow> invitations;

  bool get isEmpty => held.isEmpty && applications.isEmpty && invitations.isEmpty;

  /// The roles the account could switch to, i.e. every held role but the one in
  /// force.
  List<RoleSwitchEntry> get switchable =>
      held.where((RoleSwitchEntry entry) => !entry.current).toList();
}

/// Builds the sheet's content from the account and the same [RoleFacts] the
/// drawers read.
///
/// The invitations and the applications are [roleRows]' own lists for the
/// current role, not a second copy: whatever the rule says about a role the
/// account does not hold is what «أضف دور» offers, and whatever it says about
/// an application in flight is what «طلباتك» shows.
RoleSwitcher roleSwitcher({
  required AppUser? user,
  required RoleFacts facts,
  required UserRole current,
}) {
  if (user == null) return const RoleSwitcher(held: <RoleSwitchEntry>[], applications: <RoleRow>[], invitations: <RoleRow>[]);

  // The active role is the one the database says is active. A drawer opened for
  // a role the account is not currently acting as still marks the active one,
  // because «الدور الحالي» means the account's state, not the drawer's.
  final UserRole active = user.hasRole(user.role) ? user.role : current;

  final List<RoleRow> rows = roleRows(user: user, facts: facts, servedRole: current);

  // "Holds" is the account's roles plus any role the rule already treats as
  // work. A kitchen the operator has linked is hers even when `users.roles` has
  // not caught up yet — `roleRows` says so by giving her the panel, and the
  // sheet must not then offer her «كن طبّاخ» or hide her own kitchen.
  final List<UserRole> heldRoles = <UserRole>[];
  void hold(UserRole role) {
    if (!heldRoles.contains(role)) heldRoles.add(role);
  }

  hold(active);
  for (final UserRole role in user.roles) {
    if (user.hasRole(role)) hold(role);
  }
  for (final RoleRow row in rows) {
    if (row.kind == RoleRowKind.work) hold(row.role);
  }
  if (user.hasRole(current)) hold(current);
  // `admin` is not a role anybody switches into from a phone menu; it stays out
  // of the list unless it is the role already in force.
  final List<RoleSwitchEntry> held = <RoleSwitchEntry>[
    for (final UserRole role in heldRoles)
      if (role != UserRole.admin || role == active)
        RoleSwitchEntry(
          role: role,
          current: role == active,
          icon: roleIcon(role),
          labelKey: roleLabelKey(role),
          location: roleLanding(role),
        ),
  ];

  return RoleSwitcher(
    held: held,
    applications: rows.where((RoleRow row) => row.kind == RoleRowKind.application).toList(),
    invitations: rows.where((RoleRow row) => row.kind == RoleRowKind.invitation).toList(),
  );
}
