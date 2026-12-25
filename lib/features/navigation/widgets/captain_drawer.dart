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
import '../../captain/presentation/widgets/go_online_gate.dart';
import '../role_navigation.dart';
import 'role_switch_sheet.dart';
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
      if (value) {
        // The same four checks the dashboard makes: the drawer is on every
        // captain screen, and a switch that refuses for a different reason here
        // than there is two switches that mean nothing.
        final GoOnlineRefusal? refusal = await captainGoOnlineRefusal(context, ref);
        if (!mounted) return;
        if (refusal != null) {
          if (refusal.hasWords) {
            // The fix travels with the sentence: opening the location settings
            // is one tap from the refusal, not a hunt through the phone.
            showAppSnack(
              context,
              refusal.reason,
              error: true,
              actionLabel: refusal.hasAction ? refusal.actionLabel : null,
              onAction: refusal.onAction == null
                  ? null
                  : () => unawaited(refusal.onAction!()),
            );
          }
          return;
        }
      }
      await ref.read(captainAvailabilityProvider.notifier).toggle(value);
      ref.invalidate(captainProfileProvider);
    } catch (error) {
      // The server's own sentence, not «تعذّر تنفيذ الطلب»: a captain told his
      // wallet is short can act on it; a captain told nothing cannot.
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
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
                online ? l10n.t('captainDashboardAvailable') : l10n.t('captainDashboardUnavailable'),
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
    // The role block is one row now: «تبديل الدور», naming the role in force.
    // What used to be a row per role — the work of a role he holds, the
    // invitation to one he does not — lives in the sheet that row opens.
    final RoleSwitcher switcher = roleSwitcher(
      user: user,
      facts: facts,
      current: UserRole.captain,
    );
    final RoleSwitchEntry? inForce = switcher.held
        .where((RoleSwitchEntry entry) => entry.current)
        .firstOrNull;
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
                  // «الرحلات المدرسية» is the captain's own work when he has
                  // switched the school service on, so it belongs in his trips
                  // group — not in the role block, which is one row now. It is
                  // the captain's switch that decides it, not the app-wide
                  // flag: a captain who drives a line keeps his row.
                  if (facts.schoolServiceOn)
                    DrawerNavItem(
                      id: 'school_trips',
                      keyPrefix: 'captain-drawer-item',
                      icon: Icons.directions_bus_rounded,
                      label: l10n.t('captain_drawer_school_trips'),
                      active: currentScreen == 'school_trips',
                      onTap: () => _go(context, AppRoutes.captainSchoolTrips, currentScreen),
                    ),
                  const Divider(height: 10),
                  DrawerSectionLabel(l10n.t('captain_drawer_account')),
                  ..._rows(context, l10n, account),
                ],
              ),
            ),
            // The role row is pinned above the footer instead of scrolling
            // with the list: the row that changes what this whole menu is
            // should be whole the moment the drawer opens, not the row cut in
            // half at rest.
            const Divider(height: 1),
            RoleSwitchRow(
              keyPrefix: 'captain-drawer-item',
              inForce: inForce,
              onOpened: () => _switchRole(context, ref, inForce),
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
  /// chose: a role change lands on that role's screen, anything else is the
  /// push every other row here does.
  Future<void> _switchRole(
    BuildContext context,
    WidgetRef ref,
    RoleSwitchEntry? inForce,
  ) async {
    final NavigatorState navigator = Navigator.of(context);
    final RoleSheetOutcome? outcome = await showRoleSwitchSheet(
      context,
      current: inForce?.role ?? UserRole.captain,
    );
    if (outcome == null) return;
    navigator.pop();
    if (!context.mounted) return;
    applyRoleSheetOutcome(context, outcome);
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
