import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/captain/presentation/providers/captain_providers.dart';
import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../../features/rider_orders/presentation/providers/order_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Shared bottom bar: الرئيسية • توصيلاتي • الدليل • الأخبار • الكابتن • المزيد
/// with live red badges for open deliveries and nearby captain requests.
class RiderShell extends ConsumerWidget {
  const RiderShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int open = ref
            .watch(myRequestsProvider)
            .valueOrNull
            ?.where((RideRequest r) => !r.status.isClosed)
            .length ??
        0;
    return _ShellScaffold(
      shell: shell,
      destinations: <_ShellDestination>[
        const _ShellDestination('الرئيسية', Icons.home_rounded, Icons.home_rounded),
        _ShellDestination('توصيلاتي', Icons.receipt_long_rounded, Icons.receipt_long_rounded, badge: open),
        const _ShellDestination('الدليل', Icons.explore_rounded, Icons.explore_rounded),
        const _ShellDestination('الأخبار', Icons.campaign_rounded, Icons.campaign_rounded),
        const _ShellDestination('الكابتن', Icons.local_taxi_rounded, Icons.local_taxi_rounded),
        const _ShellDestination('المزيد', Icons.menu_rounded, Icons.menu_rounded),
      ],
      onTap: (int index) => _go(shell, index),
    );
  }
}

class CaptainShell extends ConsumerWidget {
  const CaptainShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int nearby = ref.watch(nearbyRequestsProvider).valueOrNull?.length ?? 0;
    final int mine = ref.watch(scheduledRequestsProvider).valueOrNull?.length ?? 0;
    return _ShellScaffold(
      shell: shell,
      captain: true,
      destinations: <_ShellDestination>[
        const _ShellDestination('الرئيسية', Icons.home_rounded, Icons.home_rounded),
        _ShellDestination('توصيلاتي', Icons.receipt_long_rounded, Icons.receipt_long_rounded, badge: mine),
        const _ShellDestination('الدليل', Icons.explore_rounded, Icons.explore_rounded),
        const _ShellDestination('الأخبار', Icons.campaign_rounded, Icons.campaign_rounded),
        _ShellDestination('الكابتن', Icons.local_taxi_rounded, Icons.local_taxi_rounded, badge: nearby),
        const _ShellDestination('المزيد', Icons.menu_rounded, Icons.menu_rounded),
      ],
      onTap: (int index) => _go(shell, index),
    );
  }
}

void _go(StatefulNavigationShell shell, int index) {
  shell.goBranch(index, initialLocation: index == shell.currentIndex);
}

class _ShellDestination {
  const _ShellDestination(this.label, this.icon, this.selectedIcon, {this.badge = 0});

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int badge;
}

class _ShellScaffold extends StatelessWidget {
  const _ShellScaffold({
    required this.shell,
    required this.destinations,
    required this.onTap,
    this.captain = false,
  });

  final StatefulNavigationShell shell;
  final List<_ShellDestination> destinations;
  final ValueChanged<int> onTap;
  final bool captain;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          boxShadow: AppShadow.bottomBar,
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: onTap,
            backgroundColor: Colors.transparent,
            elevation: 0,
            height: 68,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            destinations: destinations
                .map(
                  (_ShellDestination d) => NavigationDestination(
                    icon: _withBadge(
                      Icon(d.icon, size: 23, color: AppColors.textSecondary),
                      d.badge,
                    ),
                    selectedIcon: _withBadge(
                      Icon(
                        d.selectedIcon,
                        size: 23,
                        color: captain ? AppColors.primaryDark : AppColors.primary,
                      ),
                      d.badge,
                    ),
                    label: d.label,
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }

  Widget _withBadge(Widget icon, int count) {
    if (count <= 0) return icon;
    return Badge(
      backgroundColor: AppColors.danger,
      label: Text(count > 99 ? '+99' : '$count', style: const TextStyle(fontSize: 9)),
      child: icon,
    );
  }
}
