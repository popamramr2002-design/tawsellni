import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../role_navigation.dart';
import 'role_switch_sheet.dart';
import 'service_drawer.dart';

/// One courier destination: id, icon, ARB label key and location.
@immutable
class DeliveryAgentDrawerEntry {
  const DeliveryAgentDrawerEntry(this.id, this.icon, this.labelKey, this.location);

  final String id;
  final IconData icon;
  final String labelKey;
  final String location;
}

/// The courier's menu: his work, then the account, then the footer.
///
/// He reported the drawer that was not his — «غيرت الدور الى مندوب لم يتم تحديث
/// القائمة الجانبية وظهرت قائمة التى تظهر للراكب» — because a courier's screens
/// were built on the customer's drawer and nothing said otherwise. The menu a
/// screen shows is now [drawerOwnerFor]'s answer, and this is the menu it names
/// for [UserRole.deliveryAgent].
///
/// The work group is one row because the role has one screen: «شغلي», the board
/// of parcels waiting for a courier. The account rows are the same four the
/// customer's drawer carries — a courier has a wallet, notifications and
/// settings too — and the role row is the same «تبديل الدور» the other two
/// drawers pin above the footer, so the three menus cannot disagree about which
/// role the account is acting as.
class DeliveryAgentDrawer extends ConsumerWidget {
  const DeliveryAgentDrawer({super.key, required this.currentScreen});

  /// The open screen's id (`delivery_agent_work`, `wallet`, …) for the active
  /// row.
  final String currentScreen;

  static const List<DeliveryAgentDrawerEntry> work = <DeliveryAgentDrawerEntry>[
    DeliveryAgentDrawerEntry(
      'delivery_agent_work',
      Icons.delivery_dining_rounded,
      'deliveryAgentAvailableJobs',
      AppRoutes.deliveryAgentWork,
    ),
  ];

  static const List<DeliveryAgentDrawerEntry> account = <DeliveryAgentDrawerEntry>[
    DeliveryAgentDrawerEntry('wallet', Icons.account_balance_wallet_rounded, 'drawer_wallet', AppRoutes.wallet),
    DeliveryAgentDrawerEntry(
      'notifications',
      Icons.notifications_none_rounded,
      'drawer_notifications',
      AppRoutes.notifications,
    ),
    DeliveryAgentDrawerEntry('settings', Icons.settings_rounded, 'drawer_settings', AppRoutes.settings),
  ];

  /// Every destination in order, for tests and the admin preview.
  static List<DeliveryAgentDrawerEntry> get all =>
      <DeliveryAgentDrawerEntry>[...work, ...account];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    // The role rule, from the one place that states it. The courier role is not
    // a row here: this drawer *is* his work, and it is already above these rows.
    final RoleFacts facts = RoleFacts.watch(ref, user: user);
    final RoleSwitcher switcher = roleSwitcher(
      user: user,
      facts: facts,
      current: UserRole.deliveryAgent,
    );
    final RoleSwitchEntry? inForce = switcher.held
        .where((RoleSwitchEntry entry) => entry.current)
        .firstOrNull;
    return Drawer(
      key: const ValueKey<String>('delivery-agent-drawer'),
      backgroundColor: AppColors.surface,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            UserDrawerHeader(
              name: Numbers.western(user?.name ?? ''),
              phone: user?.phone ?? '',
              rating: (user?.ratingsCount ?? 0) > 0 ? user?.rating : null,
              onTap: () => _go(context, AppRoutes.account, currentScreen),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  DrawerSectionLabel(l10n.t('deliveryAgentWorkTitle')),
                  ..._rows(context, l10n, work),
                  const Divider(height: 18),
                  DrawerSectionLabel(l10n.t('drawer_account')),
                  ..._rows(context, l10n, account),
                ],
              ),
            ),
            // Pinned above the footer for the same reason the other two drawers
            // pin it: the row that changes what this whole menu is should be
            // whole the moment the drawer opens.
            const Divider(height: 1),
            RoleSwitchRow(
              keyPrefix: 'delivery-agent-drawer-item',
              inForce: inForce,
              onOpened: () => _switchRole(context, inForce),
            ),
            const Divider(height: 1),
            const LanguageDrawerItem(),
            const LogoutDrawerItem(),
            AppSpacing.h8,
          ],
        ),
      ),
    );
  }

  /// Opens the role sheet, then closes this drawer and follows what the sheet
  /// chose: a role change lands on that role's screen, anything else is the push
  /// every other row here does.
  Future<void> _switchRole(BuildContext context, RoleSwitchEntry? inForce) async {
    final NavigatorState navigator = Navigator.of(context);
    final RoleSheetOutcome? outcome = await showRoleSwitchSheet(
      context,
      current: inForce?.role ?? UserRole.deliveryAgent,
    );
    if (outcome == null) return;
    navigator.pop();
    if (!context.mounted) return;
    applyRoleSheetOutcome(context, outcome);
  }

  List<Widget> _rows(
    BuildContext context,
    AppLocalizations l10n,
    List<DeliveryAgentDrawerEntry> entries,
  ) {
    return <Widget>[
      for (final DeliveryAgentDrawerEntry entry in entries)
        DrawerNavItem(
          id: entry.id,
          keyPrefix: 'delivery-agent-drawer-item',
          icon: entry.icon,
          label: l10n.t(entry.labelKey),
          active: currentScreen == entry.id,
          onTap: () => _go(context, entry.location, currentScreen),
        ),
    ];
  }
}

/// Closes the drawer, then pushes — unless the destination is already open,
/// where a push would rebuild the screen and lose its scroll position.
void _go(BuildContext context, String location, String currentScreen) {
  final GoRouter router = GoRouter.of(context);
  final String id = switch (location) {
    AppRoutes.deliveryAgentWork => 'delivery_agent_work',
    AppRoutes.wallet => 'wallet',
    AppRoutes.notifications => 'notifications',
    AppRoutes.settings => 'settings',
    AppRoutes.account => 'account',
    _ => '',
  };
  Navigator.of(context).pop();
  if (id.isNotEmpty && id == currentScreen) return;
  unawaited(router.push<void>(location));
}
