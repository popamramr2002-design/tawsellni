import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/format/numbers.dart';
import '../../../core/config/build_stamp.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../features/auth/domain/entities/app_user.dart';
import '../../../features/auth/presentation/providers/auth_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notifications_screen.dart';
import '../../../core/cache/app_cache.dart';
import '../../rider_orders/data/booking_rules.dart';
import '../../rider_orders/data/platform_services.dart';
import '../../rider_orders/data/service_art_settings.dart';
import '../../rider_orders/data/vehicle_details.dart';
import '../../rider_orders/data/vehicle_options.dart';
import '../../rides/data/ride_zone_settings.dart';
import '../../rides/providers/ride_providers.dart'
    show pricingRulesProvider, rideBookingProvider, RideBookingState;
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import 'widgets/home_header.dart';
import 'widgets/home_planned_card.dart';
import 'widgets/home_service_rail.dart';

/// `/home` — where the rider is starting from, one question, the on-demand
/// services, and the planned products.
///
/// The rows come from the admin-managed `services` table
/// (`PlatformServicesCatalog`), so hiding or adding a service in the dashboard
/// changes this screen without an app release. The cut that matters is
/// on-demand versus planned: matching, pricing and cancellation differ between
/// them, so the school subscription is never a tile next to a car in minutes.
///
/// The rail lives in [HomeServiceRail], the top block in [HomeHeader] and the
/// planned cards in [HomePlannedCard], so the layout can be reordered or
/// replaced without touching this file's routing, the catalogue's visibility
/// rules or the feature flags.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const String screenKey = 'home-screen';

  /// Pull-to-refresh re-reads every admin row the app shows, so a change in
  /// the dashboard (services, vehicles, prices, zones) lands without a restart.
  Future<void> _reload(WidgetRef ref) async {
    AppCache.invalidateAll();
    await Future.wait(<Future<void>>[
      PlatformServicesCatalog.applyRemote(),
      ServiceArtSettings.applyRemote(),
      VehicleOptionsSettings.applyRemote(),
      VehicleDetailsSettings.applyRemote(),
      BookingRules.applyRemote(),
      RideZoneSettings.applyRemote(),
    ]);
    ref.invalidate(pricingRulesProvider);
    ref.read(platformServicesVersionProvider.notifier).state++;
    ref.read(catalogRefreshTickProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    ref.watch(platformServicesVersionProvider);
    final List<PlatformService> services = PlatformServicesCatalog.active;
    final List<PlatformService> onDemand = services
        .where((PlatformService service) => !service.isSchool)
        .toList();
    final PlatformService? school =
        services.where((PlatformService service) => service.isSchool).firstOrNull;
    final RideRequest? active = ref
        .watch(myRequestsProvider)
        .valueOrNull
        ?.where((RideRequest request) => !request.status.isClosed)
        .firstOrNull;
    final int unread = ref
            .watch(notificationsProvider)
            .valueOrNull
            ?.where((AppNotification n) => n.readAt == null)
            .length ??
        0;
    final AppUser? user = ref.watch(currentUserProvider);
    // A name typed with Arabic-Indic digits is shown in Latin ones like every
    // other number in the app; the stored value is not touched.
    final String name = Numbers.western((user?.name ?? '').trim());
    // The address line reads the real booking draft, not a copy of it: it is the
    // pickup the next ride will start from, and tapping it opens the screen that
    // changes it.
    final RideBookingState booking = ref.watch(rideBookingProvider);
    final String? address = booking.from.isEmpty ? null : booking.from.label;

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
      body: RefreshIndicator(
        onRefresh: () => _reload(ref),
        child: ListView(
          // A short list must still overscroll, or pull-to-refresh dies.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s12,
            AppSpacing.s16,
            AppSpacing.s24,
          ),
          children: <Widget>[
            // The bundle this screen came from, before anything else on the
            // page: every capture of the home screen then carries its own
            // version, and a stale service-worker copy is visible on sight.
            const _BuildStamp(),
            HomeHeader(
              greeting:
                  l10n.t('homeGreeting', <String, Object?>{'name': name}).trim(),
              address: address,
              addressHint: l10n.t('homeAddressHint'),
              onAddressTap: () => context.push(AppRoutes.rideIntra),
              // Contextual: a rider with a live order is asked a different
              // question than one who is starting from scratch.
              question: active == null
                  ? l10n.t('homeQuestion')
                  : l10n.t('homeQuestionActive'),
              activeOrder: active == null ? null : _ActiveOrderCard(request: active),
            ),
            // A cook may order from any kitchen, so she may stand on this home -
            // it is a customer's home and she is a customer. What she must never
            // be is stranded on it: the way back to her own panel is here, in
            // plain sight, rather than only in a drawer that may not list it yet.
            // Nothing else about this screen is cook-aware, on purpose - a
            // second home screen for a role that also buys food is one more
            // screen to keep in step.
            if (user?.isCook ?? false) ...<Widget>[
              AppSpacing.h16,
              AppCard(
                onTap: () => context.push(AppRoutes.cook),
                child: Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.s8),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: AppRadius.mdAll,
                      ),
                      child: Icon(Icons.soup_kitchen_rounded,
                          size: 20, color: AppColors.primaryDark),
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Text(
                        l10n.t('cookPanelEntry'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const Icon(Icons.chevron_left_rounded),
                  ],
                ),
              ),
            ],
            AppSpacing.h20,
            HomeServiceRail(
              services: onDemand,
              emptyMessage: l10n.t('homeNoServices'),
              onOpen: (PlatformService service) => _openService(context, service),
            ),
            AppSpacing.h20,
            HomePlannedCard(
              id: 'travel',
              icon: Icons.add_road_rounded,
              title: l10n.t('ride_inter'),
              subtitle: l10n.t('ride_inter_desc'),
              // No catalogue row owns this card, so it wears the brand colour.
              colorTheme: '',
              onTap: () => context.push(AppRoutes.rideInter),
            ),
            if (school != null) ...<Widget>[
              AppSpacing.h12,
              HomePlannedCard(
                id: 'school',
                icon: school.iconData,
                title: school.name,
                subtitle: school.description,
                colorTheme: school.colorTheme,
                imageUrl: school.imageUrl,
                onTap: () => _openService(context, school),
              ),
            ],
            AppSpacing.h20,
            const _HomeSecondaryActions(),
          ],
        ),
      ),
    );
  }

  void _openService(BuildContext context, PlatformService service) {
    if (service.code == 'ride') {
      // «الركاب» is the inside-city product: city fleet (ملاكي / موتوسيكل /
      // توك توك), tier forced to Intra, and the class is chosen there, never
      // here. Between-city travel has its own card below the rail.
      context.push(AppRoutes.rideIntra);
    } else if (service.code == 'ship') {
      context.push(AppRoutes.ship);
    } else if (service.code == 'delivery_agent') {
      context.push(AppRoutes.deliveryAgent);
    } else if (service.code == 'grocery') {
      context.push(AppRoutes.market);
    } else if (service.code == 'kitchens') {
      // Home food: the kitchens in the customer's area, then one kitchen.
      context.push(AppRoutes.kitchens);
    } else if (service.code == 'school') {
      context.push(AppRoutes.school);
    } else {
      context.push(AppRoutes.platformService(service.code));
    }
  }
}

/// The build the screen came from. Short, quiet, and always above the fold.
class _BuildStamp extends StatelessWidget {
  const _BuildStamp();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s4),
      child: Text(
        'build $kBuildStamp',
        key: const ValueKey<String>('build-stamp'),
        textAlign: TextAlign.center,
        style: AppTextStyles.caption11(AppColors.textSecondary),
      ),
    );
  }
}

/// A live order sits above the question: the rider opens the app to check it,
/// not to pick a service again.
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

/// The entries the rail and the planned cards have no slot for.
///
/// Neither is the only way to its screen: the ride booking screen carries the
/// same guest toggle and the same safety button. They stay here at the lowest
/// weight instead of being dropped, so nothing a rider could reach yesterday is
/// gone today.
class _HomeSecondaryActions extends StatelessWidget {
  const _HomeSecondaryActions();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          ListTile(
            key: const ValueKey<String>('home-guest'),
            leading: Icon(Icons.person_add_alt_1_rounded, color: AppColors.primary),
            title: Text(l10n.t('guestSectionTitle'), style: theme.textTheme.bodyMedium),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.push(AppRoutes.rideGuest),
          ),
          const Divider(height: 1),
          ListTile(
            key: const ValueKey<String>('home-safety-centre'),
            leading: Icon(Icons.shield_outlined, color: AppColors.primary),
            title: Text(l10n.t('safetyAndPrivacy'), style: theme.textTheme.bodyMedium),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => context.pushSafetySettings(),
          ),
        ],
      ),
    );
  }
}
