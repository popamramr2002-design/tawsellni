import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../features/_placeholders/placeholder_screen.dart';
import '../../features/captain/presentation/captain_home_screen.dart';
import '../../features/captain/presentation/captain_profile_screen.dart';
import '../../features/captain/presentation/scheduled_requests_screen.dart';
import '../../features/profile/presentation/account_screen.dart';
import '../../features/rider_orders/presentation/deliveries_screen.dart';
import '../../features/rider_orders/presentation/rider_home_screen.dart';
import '../../features/wallet/presentation/wallet_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_shadows.dart';
import '../theme/app_theme.dart';
import 'routes.dart';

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

/// Material 3 [NavigationBar] shared by the four-tab shells.
///
/// Keys (`'<prefix>-tab-0'` … `'<prefix>-tab-3'`) and the [Semantics] label are
/// part of the Step 2 contract: tests and the admin preview address tabs by key.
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
      label: Text(badge > 99 ? '+99' : '$badge', style: const TextStyle(fontSize: 9)),
      child: painted,
    );
  }
}

/// Scaffold for a four-tab shell: SafeArea body + [AppNavigationBar] wired to
/// the branch navigator.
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

/// Rider — الرئيسية | طلباتي | المحفظة | حسابي
class RiderShell4 extends StatelessWidget {
  const RiderShell4({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const String prefix = 'rider4';
  static const List<ShellTab> tabs = <ShellTab>[
    ShellTab('الرئيسية', Icons.home_outlined, Icons.home_rounded),
    ShellTab('طلباتي', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
    ShellTab('المحفظة', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded),
    ShellTab('حسابي', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) =>
      AppShellScaffold(shell: shell, tabs: tabs, prefix: prefix);
}

/// Captain — الرئيسية | رحلاتي | المحفظة | حسابي
class CaptainShell4 extends StatelessWidget {
  const CaptainShell4({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const String prefix = 'captain4';
  static const List<ShellTab> tabs = <ShellTab>[
    ShellTab('الرئيسية', Icons.dashboard_outlined, Icons.dashboard_rounded),
    ShellTab('رحلاتي', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
    ShellTab('المحفظة', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded),
    ShellTab('حسابي', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) =>
      AppShellScaffold(shell: shell, tabs: tabs, prefix: prefix);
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

/// The four-tab shells as router branches, added next to the six-tab ones.
///
/// Rider and Captain tabs reuse the real existing screens; Parent and Admin
/// tabs open placeholders until Steps 5+.
List<RouteBase> step2ShellRoutes() => <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (_, __, StatefulNavigationShell shell) => RiderShell4(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.riderShellHome, builder: (_, __) => const RiderHomeScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.riderShellOrders, builder: (_, __) => const DeliveriesScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.riderShellWallet, builder: (_, __) => const WalletScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.riderShellProfile, builder: (_, __) => const AccountScreen()),
          ]),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, __, StatefulNavigationShell shell) => CaptainShell4(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.captainShellDashboard, builder: (_, __) => const CaptainHomeScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.captainShellTrips, builder: (_, __) => const ScheduledRequestsScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.captainShellWallet, builder: (_, __) => const WalletScreen(captainView: true)),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(path: AppRoutes.captainShellProfile, builder: (_, __) => const CaptainProfileScreen()),
          ]),
        ],
      ),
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
              builder: (_, __) => const PlaceholderScreen(title: 'نظرة عامة', icon: Icons.insights_rounded),
            ),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.adminServices,
              builder: (_, __) => const PlaceholderScreen(title: 'الخدمات', icon: Icons.grid_view_rounded),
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
              builder: (_, __) => const PlaceholderScreen(title: 'إعدادات المنصة', icon: Icons.settings_rounded),
            ),
          ]),
        ],
      ),
    ];
