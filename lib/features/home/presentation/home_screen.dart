import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../market/presentation/providers/market_providers.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notifications_screen.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';

/// `/home` — the service hub.
///
/// Part I removed the mixing, not the home: four cards (داخل المدينة، خارج
/// المدينة، شحن، بقالة) plus the school line, each opening one dedicated screen.
/// The drawer carries the three services that are not ride-hailing (طازة ماركت،
/// دورات، صنايعي) and the account shortcuts.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const String screenKey = 'home-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final RideRequest? active = ref
        .watch(myRequestsProvider)
        .valueOrNull
        ?.where((RideRequest request) => !request.status.isClosed)
        .firstOrNull;
    final int cart = ref.watch(cartProvider).count;
    final int unread = ref
            .watch(notificationsProvider)
            .valueOrNull
            ?.where((AppNotification n) => n.readAt == null)
            .length ??
        0;

    return ServiceScaffold(
      serviceId: 'home',
      title: l10n.t('homeTitle'),
      screenKey: const ValueKey<String>(HomeScreen.screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('home-notifications'),
          tooltip: l10n.t('drawer_notifications'),
          onPressed: () => context.push(AppRoutes.notifications),
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
        ),
      ],
      body: ListView(
        padding: AppSpacing.page,
        children: <Widget>[
          if (active != null) ...<Widget>[
            _ActiveOrderCard(request: active),
            AppSpacing.h16,
          ],
          Text(l10n.t('homeChooseService'), style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            childAspectRatio: 1.12,
            mainAxisSpacing: AppSpacing.s12,
            crossAxisSpacing: AppSpacing.s12,
            children: <Widget>[
              _ServiceTile(
                id: 'intra',
                icon: Icons.local_taxi_rounded,
                title: l10n.t('ride_intra'),
                subtitle: l10n.t('ride_intra_desc'),
                color: AppColors.primary,
                onTap: () => context.push(AppRoutes.rideIntra),
              ),
              _ServiceTile(
                id: 'inter',
                icon: Icons.add_road_rounded,
                title: l10n.t('ride_inter'),
                subtitle: l10n.t('ride_inter_desc'),
                color: AppColors.primaryDark,
                onTap: () => context.push(AppRoutes.rideInter),
              ),
              _ServiceTile(
                id: 'ship',
                icon: Icons.local_shipping_rounded,
                title: l10n.t('drawer_ship'),
                subtitle: l10n.t('home_ship_desc'),
                color: const Color(0xFF0F766E),
                onTap: () => context.push(AppRoutes.ship),
              ),
              _ServiceTile(
                id: 'grocery',
                icon: Icons.shopping_basket_rounded,
                title: l10n.t('drawer_grocery'),
                subtitle: l10n.t('home_grocery_desc'),
                color: const Color(0xFF15803D),
                badge: cart,
                onTap: () => context.push(AppRoutes.grocery),
              ),
            ],
          ),
          AppSpacing.h16,
          _SchoolCard(onTap: () => context.push(AppRoutes.school)),
          AppSpacing.h24,
        ],
      ),
      floatingActionButton: cart == 0
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey<String>('home-cart-fab'),
              onPressed: () => context.push(AppRoutes.market),
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.shopping_bag_rounded),
              label: Text(l10n.t('home_grocery_cart', <String, Object?>{'count': cart})),
            ),
    );
  }
}

/// A live order sits above the grid: the rider opens the app to check it, not to
/// pick a service again.
class _ActiveOrderCard extends StatelessWidget {
  const _ActiveOrderCard({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('home-active-order'),
      onTap: () => context.pushRideTracking(request.id),
      color: AppColors.primarySoft,
      borderColor: AppColors.primary,
      child: Row(
        children: <Widget>[
          Icon(Icons.route_rounded, color: AppColors.primaryDark),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.t('home_active_order'), style: theme.textTheme.labelSmall),
                Text(
                  request.dropoff?.address ?? request.pickup.address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(request.status.label, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
    );
  }
}

/// One of the four service cards. `home-card-<id>` is the test/preview key.
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
    this.badge = 0,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: AppRadius.lgAll,
      child: InkWell(
        key: ValueKey<String>('home-card-$id'),
        borderRadius: AppRadius.lgAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: color, borderRadius: AppRadius.mdAll),
                    child: Icon(icon, color: Colors.white, size: 22),
                  ),
                  const Spacer(),
                  if (badge > 0)
                    Badge(
                      backgroundColor: AppColors.danger,
                      label: Text('$badge', style: const TextStyle(fontSize: 9)),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SchoolCard extends StatelessWidget {
  const _SchoolCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    const Color violet = Color(0xFF6C2BD9);
    return AppCard(
      onTap: onTap,
      key: const ValueKey<String>('home-card-school'),
      color: violet.withValues(alpha: 0.06),
      borderColor: violet.withValues(alpha: 0.28),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(color: violet, borderRadius: AppRadius.mdAll),
            child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.t('home_school_title'), style: theme.textTheme.titleSmall),
                Text(l10n.t('home_school_desc'), style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
    );
  }
}
