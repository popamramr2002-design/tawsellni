import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../captain/presentation/providers/captain_providers.dart';
import '../../captain/presentation/widgets/active_vehicle_gate.dart';
import '../role_navigation.dart';
import 'service_drawer.dart';
import '../../../core/format/numbers.dart';

/// Avatar, name, vehicle and the availability switch.
///
/// The switch lives here on purpose: a captain who wants to stop receiving
/// requests should not have to open the dashboard first, and the drawer is on
/// every captain screen.
class CaptainDrawerHeader extends ConsumerStatefulWidget {
  const CaptainDrawerHeader({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  ConsumerState<CaptainDrawerHeader> createState() => _CaptainDrawerHeaderState();
}

class _CaptainDrawerHeaderState extends ConsumerState<CaptainDrawerHeader> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    setState(() => _busy = true);
    try {
      if (value && !await ensureActiveVehicle(context, ref)) return;
      if (!mounted) return;
      await ref.read(captainAvailabilityProvider.notifier).toggle(value);
      ref.invalidate(captainProfileProvider);
    } catch (_) {
      if (mounted) showAppSnack(context, context.l10n.t('captain_drawer_toggle_failed'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final AppUser? user = ref.watch(currentUserProvider);
    final bool online = ref.watch(captainAvailabilityProvider).valueOrNull ?? false;
    final String name = Numbers.western(user?.name ?? '');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s20,
        AppSpacing.s20,
        AppSpacing.s12,
      ),
      decoration: BoxDecoration(gradient: AppColors.headerGradient),
      child: Column(
        children: <Widget>[
          InkWell(
            key: const ValueKey<String>('captain-drawer-header'),
            onTap: widget.onTap,
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.white.withValues(alpha: 0.25),
                  child: name.isEmpty
                      ? const Icon(Icons.local_taxi_rounded, color: Colors.white, size: 24)
                      : Text(
                          name.characters.first,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name.isEmpty ? l10n.t('drawer_user_fallback') : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if ((user?.ratingsCount ?? 0) > 0) ...<Widget>[
                        const SizedBox(height: 2),
                        Row(
                          children: <Widget>[
                            const Icon(Icons.star_rounded, size: 14, color: Colors.white),
                            const SizedBox(width: 3),
                            Text(
                              (user?.rating ?? 0).fmt(1),
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded, color: Colors.white70),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Icon(
                online ? Icons.bolt_rounded : Icons.pause_circle_outline_rounded,
                size: 18,
                color: Colors.white,
              ),
              const SizedBox(width: 6),
              Text(
                online ? l10n.t('captain_drawer_online') : l10n.t('captain_drawer_offline'),
                style: theme.textTheme.labelMedium?.copyWith(color: Colors.white),
              ),
              const Spacer(),
              Switch(
                key: const ValueKey<String>('captain-drawer-online'),
                value: online,
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.accent,
                onChanged: _busy ? null : _toggle,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One captain destination: id, icon, ARB label key and location.
@immutable
class CaptainDrawerEntry {
  const CaptainDrawerEntry(this.id, this.icon, this.labelKey, this.location);

  final String id;
  final IconData icon;
  final String labelKey;
  final String location;
}

/// Captain navigation: three groups (الرئيسية، الرحلات، الحساب), then the
/// language row and logout. It replaces the six-tab bottom bar Part J removed.
class CaptainDrawer extends ConsumerWidget {
  const CaptainDrawer({super.key, required this.currentScreen});

  /// The open screen's id (`dashboard`, `ride_requests`, …) for the active row.
  final String currentScreen;

  static const List<CaptainDrawerEntry> main = <CaptainDrawerEntry>[
    CaptainDrawerEntry(
      'dashboard',
      Icons.dashboard_rounded,
      'captain_drawer_dashboard',
      AppRoutes.captainDashboard,
    ),
  ];

  static const List<CaptainDrawerEntry> trips = <CaptainDrawerEntry>[
    CaptainDrawerEntry(
      'ride_requests',
      Icons.local_taxi_rounded,
      'captain_drawer_ride_requests',
      AppRoutes.captainRideRequests,
    ),
    CaptainDrawerEntry(
      'ship_requests',
      Icons.local_shipping_rounded,
      'captain_drawer_ship_requests',
      AppRoutes.captainShipRequests,
    ),
    // «الرحلات المدرسية» is not here: it is a role row (a captain who drives a
    // school line), so it comes from `roleRows` with every other role row and
    // the school switch is read in one place instead of two.
  ];

  static const List<CaptainDrawerEntry> account = <CaptainDrawerEntry>[
    CaptainDrawerEntry('earnings', Icons.savings_rounded, 'captain_drawer_earnings', AppRoutes.captainEarnings),
    CaptainDrawerEntry(
      'trips_history',
      Icons.receipt_long_rounded,
      'captain_drawer_trips_history',
      AppRoutes.captainTripsHistory,
    ),
    CaptainDrawerEntry(
      'notifications',
      Icons.notifications_none_rounded,
      'captain_drawer_notifications',
      AppRoutes.captainNotifications,
    ),
    CaptainDrawerEntry('settings', Icons.settings_rounded, 'captain_drawer_settings', AppRoutes.captainSettings),
  ];

  /// Every destination in order, for tests and the admin preview.
  static List<CaptainDrawerEntry> get all =>
      <CaptainDrawerEntry>[...main, ...trips, ...account];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    // The role rule, from the one place that states it. The captain role is not
    // in this list: this drawer *is* the captain's work, and it is already
    // above these rows, so listing it again would show the same role twice.
    final RoleFacts facts = RoleFacts.watch(ref, user: user);
    final List<RoleRow> roles = roleRows(
      user: user,
      facts: facts,
      servedRole: UserRole.captain,
    );
    return Drawer(
      key: const ValueKey<String>('captain-drawer'),
      backgroundColor: AppColors.surface,
      child: SafeArea(
        child: Column(
          children: <Widget>[
            CaptainDrawerHeader(onTap: () => _go(context, AppRoutes.captainProfile, currentScreen)),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  DrawerSectionLabel(l10n.t('captain_drawer_main')),
                  ..._rows(context, l10n, main),
                  // A cook drives, and she also eats: her rule is that a cook
                  // orders from other kitchens, and the drawer is the one menu
                  // that is on every screen she works from. Her own panel is a
                  // role row below; this is the customer's storefront, and
                  // without it she has no way to it from here at all.
                  if (user?.hasRole(UserRole.cook) ?? false)
                    DrawerNavItem(
                      id: 'kitchens',
                      keyPrefix: 'captain-drawer-item',
                      icon: Icons.restaurant_menu_rounded,
                      label: l10n.t('kitchenListTitle'),
                      active: currentScreen == 'kitchens',
                      onTap: () => _go(context, AppRoutes.kitchens, currentScreen),
                    ),
                  const Divider(height: 10),
                  DrawerSectionLabel(l10n.t('captain_drawer_trips')),
                  ..._rows(context, l10n, trips),
                  const Divider(height: 10),
                  DrawerSectionLabel(l10n.t('captain_drawer_account')),
                  ..._rows(context, l10n, account),
                ],
              ),
            ),
            // The role rows are pinned above the footer instead of scrolling
            // with the list. They were the last children of the list, so at
            // rest the bottom one was cut in half by the footer — the row a
            // captain needs to leave this drawer was the row he could not see.
            // Pinned, every role row is whole the moment the drawer opens.
            const Divider(height: 1),
            // The heading only when there is a role row to head: a signed-out
            // menu has none, and a label over a single activation row is noise.
            if (roles.isNotEmpty) DrawerSectionLabel(l10n.t('drawerRoles')),
            ..._roleRows(context, ref, l10n, roles),
            DrawerNavItem(
              id: 'role-activation',
              keyPrefix: 'captain-drawer-item',
              icon: Icons.verified_user_rounded,
              label: l10n.t('drawerRoleActivation'),
              onTap: () {
                Navigator.of(context).pop();
                context.push(AppRoutes.roleActivation);
              },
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

  /// The role rows: work for a role he holds, an invitation for one he does not.
  List<Widget> _roleRows(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    List<RoleRow> rows,
  ) {
    return <Widget>[
      for (final RoleRow row in rows)
        DrawerNavItem(
          id: row.id,
          keyPrefix: 'captain-drawer-item',
          icon: row.icon,
          label: l10n.t(row.labelKey),
          active: currentScreen == row.id,
          onTap: () => _openRole(context, ref, row),
        ),
    ];
  }

  /// Opens a role row. A row for a role he holds but is not acting in makes
  /// that role active first: the destination is then his to open rather than a
  /// screen the router has to turn him away from.
  Future<void> _openRole(BuildContext context, WidgetRef ref, RoleRow row) async {
    final NavigatorState navigator = Navigator.of(context);
    final UserRole? activates = row.activates;
    if (activates == null) {
      navigator.pop();
      if (context.mounted) unawaited(GoRouter.of(context).push<void>(row.location));
      return;
    }
    try {
      await ref.read(authControllerProvider.notifier).switchActiveRole(activates);
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
      return;
    }
    navigator.pop();
    if (context.mounted) unawaited(GoRouter.of(context).push<void>(row.location));
  }

  List<Widget> _rows(
    BuildContext context,
    AppLocalizations l10n,
    List<CaptainDrawerEntry> entries,
  ) {
    return <Widget>[
      for (final CaptainDrawerEntry entry in entries)
        DrawerNavItem(
          id: entry.id,
          keyPrefix: 'captain-drawer-item',
          icon: entry.icon,
          label: l10n.t(entry.labelKey),
          active: currentScreen == entry.id,
          onTap: () => _go(context, entry.location, currentScreen),
        ),
    ];
  }
}

/// Closes the drawer, then pushes — unless the destination is already open,
/// where a push would rebuild the screen and lose its scroll position. `push`
/// rather than `go` keeps Back moving to the previous captain screen instead of
/// closing the app.
void _go(BuildContext context, String location, String currentScreen) {
  final String id = switch (location) {
    AppRoutes.captainDashboard => 'dashboard',
    AppRoutes.captainRideRequests => 'ride_requests',
    AppRoutes.captainShipRequests => 'ship_requests',
    AppRoutes.captainSchoolTrips => 'school_trips',
    AppRoutes.captainEarnings => 'earnings',
    AppRoutes.captainTripsHistory => 'trips_history',
    AppRoutes.captainNotifications => 'notifications',
    AppRoutes.captainSettings => 'settings',
    AppRoutes.kitchens => 'kitchens',
    _ => '',
  };
  Navigator.of(context).pop();
  if (id.isNotEmpty && id == currentScreen) return;
  unawaited(GoRouter.of(context).push<void>(location));
}
