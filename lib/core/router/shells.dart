import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../features/_placeholders/placeholder_screen.dart';
import '../../features/captain/presentation/captain_dashboard_screen.dart';
import '../../features/captain/presentation/captain_profile_screen.dart';
import '../../features/captain/presentation/scheduled_requests_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/profile/presentation/account_screen.dart';
import '../../features/rider_orders/presentation/deliveries_screen.dart';
import '../../features/wallet/presentation/wallet_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_shadows.dart';
import '../theme/app_theme.dart';
import 'routes.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../../features/admin/presentation/screens/admin_services_screen.dart';
import '../../features/admin/presentation/screens/admin_vehicles_screen.dart';
import '../../features/admin/presentation/screens/admin_service_art_screen.dart';
import '../../features/admin/presentation/screens/admin_settings_screen.dart';

/// One bottom-bar tab: Arabic label, icon pair and a stable key suffix.
@immutable
class ShellTab {
  const ShellTab(this.label, this.icon, this.selectedIcon, {this.badge = 0});

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  // TODO(phase-a/steps-5+): the badge count is always 0 today — no live
  // counter feeds it yet, so no tab shows a [Badge]. Wire it in Steps 5+ from
  // the real streams (unread `messages`/`notifications`, open orders, pending
  // invoices) and keep the value at 0 while loading or on error so a failed
  // fetch never paints a wrong number. Until then this field is the single
  // place to set a count: tab lists below stay `const` and must not be mutated.
  final int badge;
}

/// Material 3 [NavigationBar] used by the two placeholder shells that are left
/// (Parent, Admin).
///
/// ⚠️ Part J removed the Rider and Captain bars: both roles navigate through
/// `ServiceDrawer` / `CaptainDrawer` now. This widget is therefore **not** part
/// of the rider or captain experience any more — do not add destinations to it
/// for those roles.
class AppNavigationBar extends StatelessWidget {
  const AppNavigationBar({
    super.key,
    required this.tabs,
    required this.currentIndex,
    required this.onSelected,
    this.prefix = 'shell4',
    this.dark = false,
  });

  final List<ShellTab> tabs;
  final int currentIndex;
  final ValueChanged<int> onSelected;
  final String prefix;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color accent = dark ? AppColors.adminAccent : AppColors.primary;
    return Semantics(
      container: true,
      label: 'شريط التنقل — ${tabs.length} تبويبات',
      child: NavigationBar(
        key: ValueKey<String>('$prefix-bar'),
        selectedIndex: currentIndex,
        onDestinationSelected: onSelected,
        height: 68,
        elevation: 0,
        backgroundColor: Colors.transparent,
        indicatorColor: dark ? AppColors.adminAccent.withValues(alpha: 0.22) : accent.withValues(alpha: 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: <Widget>[
          for (int i = 0; i < tabs.length; i++)
            NavigationDestination(
              key: ValueKey<String>('$prefix-tab-$i'),
              icon: _tabIcon(tabs[i].icon, tabs[i].badge, dark ? AppColors.adminTextSecondary : AppColors.textSecondary),
              selectedIcon: _tabIcon(tabs[i].selectedIcon, tabs[i].badge, accent),
              label: tabs[i].label,
              tooltip: tabs[i].label,
            ),
        ],
      ),
    );
  }

  Widget _tabIcon(IconData icon, int badge, Color color) {
    final Widget painted = Icon(icon, size: 23, color: color);
    // TODO(phase-a/steps-5+): badges are intentionally inert in Step 2 — every
    // [ShellTab] is built with badge 0, so this branch is unreachable. Replace
    // the constant 0 with the per-tab live count (clamped to '+99') once the
    // counters exist, and add a widget test that a zero count paints no Badge.
    if (badge <= 0) return painted;
    return Badge(
      backgroundColor: AppColors.danger,
      label: Text(badge > 99 ? '+99' : '$badge', style: const TextStyle(fontSize: 12)),
      child: painted,
    );
  }
}

/// Scaffold for a tabbed shell: SafeArea body + [AppNavigationBar] wired to the
/// branch navigator. Only the Parent and Admin placeholders use it after Part J.
class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({
    super.key,
    required this.shell,
    required this.tabs,
    required this.prefix,
    this.dark = false,
  });

  final StatefulNavigationShell shell;
  final List<ShellTab> tabs;
  final String prefix;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: ValueKey<String>('$prefix-scaffold'),
      backgroundColor: dark ? AppColors.adminBg : null,
      body: SafeArea(child: shell),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? AppColors.adminSurface : Theme.of(context).colorScheme.surface,
          boxShadow: AppShadow.bottomBar,
        ),
        child: SafeArea(
          top: false,
          child: AppNavigationBar(
            tabs: tabs,
            currentIndex: shell.currentIndex,
            prefix: prefix,
            dark: dark,
            onSelected: (int index) => shell.goBranch(index, initialLocation: index == shell.currentIndex),
          ),
        ),
      ),
    );
  }
}

/// Parent — الأطفال | الفواتير | حسابي
class ParentShell extends StatelessWidget {
  const ParentShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const String prefix = 'parent4';
  static const List<ShellTab> tabs = <ShellTab>[
    ShellTab('الأطفال', Icons.child_care_rounded, Icons.child_care_rounded),
    ShellTab('الفواتير', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
    ShellTab('حسابي', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) =>
      AppShellScaffold(shell: shell, tabs: tabs, prefix: prefix);
}

/// Admin — نظرة عامة | الخدمات | المستخدمون | الإعدادات (dark)
class AdminShell extends StatelessWidget {
  const AdminShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const String prefix = 'admin4';
  static const List<ShellTab> tabs = <ShellTab>[
    ShellTab('نظرة عامة', Icons.insights_outlined, Icons.insights_rounded),
    ShellTab('الخدمات', Icons.grid_view_outlined, Icons.grid_view_rounded),
    ShellTab('المستخدمون', Icons.group_outlined, Icons.group_rounded),
    ShellTab('الإعدادات', Icons.settings_outlined, Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context) => Theme(
        data: AppTheme.adminDark(),
        child: AppShellScaffold(shell: shell, tabs: tabs, prefix: prefix, dark: true),
      );
}

/// Phase A Step 2 kept its four-tab shells here; Part J (J1/J2) removed the
/// Rider and Captain ones together with the bottom bar.
///
/// Their **paths** stay registered because `use_new_shells` still redirects a
/// legacy URL (`/home`, `/captain`) onto `/rider/*` and `/cpt/*`. Each path now
/// opens the same drawer screen as its legacy twin instead of a tab, so the flag
/// can no longer bring a bottom bar back for either role.
///
/// Parent and Admin keep their placeholder shells: they are other roles, not
/// rider/captain navigation, and their real screens arrive in Steps 5+.
List<RouteBase> step2ShellRoutes() => <RouteBase>[
      GoRoute(path: AppRoutes.riderShellHome, builder: (_, __) => const HomeScreen()),
      GoRoute(path: AppRoutes.riderShellOrders, builder: (_, __) => const DeliveriesScreen()),
      GoRoute(path: AppRoutes.riderShellWallet, builder: (_, __) => const WalletScreen()),
      GoRoute(path: AppRoutes.riderShellProfile, builder: (_, __) => const AccountScreen()),
      GoRoute(path: AppRoutes.captainShellDashboard, builder: (_, __) => const CaptainDashboardScreen()),
      GoRoute(path: AppRoutes.captainShellTrips, builder: (_, __) => const ScheduledRequestsScreen()),
      GoRoute(
        path: AppRoutes.captainShellWallet,
        builder: (_, __) => const WalletScreen(captainView: true),
      ),
      GoRoute(path: AppRoutes.captainShellProfile, builder: (_, __) => const CaptainProfileScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, __, StatefulNavigationShell shell) => ParentShell(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.parentChildren,
              builder: (_, __) => const PlaceholderScreen(title: 'أطفالي', icon: Icons.child_care_rounded),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.parentInvoices,
              builder: (_, __) => const PlaceholderScreen(title: 'فواتير أطفالي', icon: Icons.receipt_long_rounded),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.parentProfile,
              builder: (_, __) => const PlaceholderScreen(title: 'حساب ولي الأمر', icon: Icons.person_rounded),
            ),
          ]),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, __, StatefulNavigationShell shell) => AdminShell(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.adminOverview,
              builder: (_, __) => const AdminDashboardScreen(),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.adminServices,
              builder: (_, __) => const AdminServicesScreen(),
            ),
            GoRoute(
              path: AppRoutes.adminVehicles,
              builder: (_, __) => const AdminVehiclesScreen(),
            ),
            GoRoute(
              path: AppRoutes.adminServiceArt,
              builder: (_, __) => const AdminServiceArtScreen(),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.adminUsers,
              builder: (_, __) => const PlaceholderScreen(title: 'المستخدمون', icon: Icons.group_rounded),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.adminSettings,
              builder: (_, __) => const AdminSettingsScreen(),
            ),
          ]),
        ],
      ),
    ];
