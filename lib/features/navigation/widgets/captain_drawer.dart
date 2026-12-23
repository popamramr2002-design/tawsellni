import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
    CaptainDrawerEntry(
      'school_trips',
      Icons.directions_bus_rounded,
      'captain_drawer_school_trips',
      AppRoutes.captainSchoolTrips,
    ),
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
    final bool schoolEnabled =
        ref.watch(captainProfileProvider).valueOrNull?.schoolServiceEnabled ?? false;
    final List<CaptainDrawerEntry> visibleTrips = trips
        .where((CaptainDrawerEntry entry) => entry.id != 'school_trips' || schoolEnabled)
        .toList(growable: false);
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
                  const Divider(height: 18),
                  DrawerSectionLabel(l10n.t('captain_drawer_trips')),
                  ..._rows(context, l10n, visibleTrips),
                  const Divider(height: 18),
                  DrawerSectionLabel(l10n.t('captain_drawer_account')),
                  ..._rows(context, l10n, account),
                  // Unified activation gate: status, documents and role switch.
                  DrawerNavItem(
                    id: 'role-activation',
                    icon: Icons.verified_user_rounded,
                    label: 'تفعيل الأدوار',
                    active: false,
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(AppRoutes.roleActivation);
                    },
                  ),
                  if (user != null &&
                      user.role != UserRole.rider &&
                      user.hasRole(UserRole.rider))
                    DrawerNavItem(
                      id: 'switch-to-rider',
                      icon: Icons.person_rounded,
                      label: 'التبديل إلى راكب',
                      active: false,
                      onTap: () async {
                        Navigator.of(context).pop();
                        await ref
                            .read(authControllerProvider.notifier)
                            .switchActiveRole(UserRole.rider);
                        if (context.mounted) context.go(AppRoutes.riderShellHome);
                      },
                    ),
                ],
              ),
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
    _ => '',
  };
  Navigator.of(context).pop();
  if (id.isNotEmpty && id == currentScreen) return;
  unawaited(GoRouter.of(context).push<void>(location));
}
