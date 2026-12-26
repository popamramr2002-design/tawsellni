import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_config.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/format/numbers.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../features/auth/domain/entities/app_user.dart';
import '../../../features/auth/presentation/providers/auth_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/card_motion.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../support/domain/entities/support_models.dart';
import '../../support/presentation/notifications_screen.dart';
import '../../../core/cache/app_cache.dart';
import '../../rider_orders/data/booking_rules.dart';
import '../../rider_orders/data/platform_services.dart';
import '../../rider_orders/data/service_art_settings.dart';
import '../../rider_orders/data/vehicle_details.dart';
import '../../rider_orders/data/vehicle_options.dart';
import '../../rides/widgets/female_only_wait_card.dart';
import '../../rides/data/ride_zone_settings.dart';
import '../../rides/providers/ride_providers.dart'
    show pricingRulesProvider, rideBookingProvider, RideBookingState;
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import 'widgets/home_header.dart';
import 'widgets/home_planned_card.dart';
import 'widgets/home_service_grid.dart';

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
    // The catalogue keeps its last list when a read fails; asking again when it
    // is old is what stops one failed read from serving yesterday's services.
    if (AppConfig.hasSupabase && PlatformServicesCatalog.isStale) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PlatformServicesCatalog.refreshIfStale().then((_) {
          if (ref.context.mounted) {
            ref.read(platformServicesVersionProvider.notifier).state++;
          }
        });
      });
    }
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
            // The female-only wait card used to live only on the tracking
            // screen; this is the same card on the screen she comes back to, so
            // a request with no captain able to take it cannot go unnoticed.
            const FemaleOnlyWaitNotice(),
            HomeHeader(
              // One greeting, shared: `homeGreeting` filled with the rider's
              // name, and `homeGreetingAnon` when there is no name. A name is
              // never assembled here.
              greeting: name.isEmpty
                  ? l10n.t('homeGreetingAnon')
                  : l10n.t('homeGreeting', <String, Object?>{'name': name}).trim(),
              address: address,
              addressHint: l10n.t('homeAddressHint'),
              onAddressTap: () => context.push(AppRoutes.rideIntra),
              // Contextual: a rider with a live order is asked a different
              // question than one who is starting from scratch.
              // The role the account is acting in, as a chip beside the name.
              roleLabel: user?.role.label,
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
            AppSpacing.h24,
            HomeServiceGrid(
              services: onDemand,
              emptyMessage: l10n.t('homeNoServices'),
              // The launch defaults are two services. Showing them as if they
              // were the catalogue is how a phone with one bad read looks like
              // an app that only sells rides and school transport.
              catalogFailed: AppConfig.hasSupabase &&
                  !PlatformServicesCatalog.hasLoadedOnce &&
                  PlatformServicesCatalog.lastAttemptFailed,
              onRetry: () async {
                await PlatformServicesCatalog.applyRemote();
                if (context.mounted) {
                  ref.read(platformServicesVersionProvider.notifier).state++;
                }
              },
              onOpen: (PlatformService service) => _openService(context, service),
            ),
            AppSpacing.h24,
            CardMotion(
              index: 6,
              child: HomePlannedCard(
                id: 'travel',
                icon: Icons.route_rounded,
                title: l10n.t('ride_inter'),
                subtitle: l10n.t('ride_inter_desc'),
                // No catalogue row owns this card, so it wears the brand colour.
                colorTheme: '',
                // The panel's own row for this card (`intercity` in
                // `app_settings.service_art`), so the picture comes from the
                // dashboard like every other card's.
                imageUrl: _artImage('intercity'),
                glyphSize: 56,
                onTap: () => context.push(AppRoutes.rideInter),
              ),
            ),
            if (school != null) ...<Widget>[
              AppSpacing.h16,
              CardMotion(
                index: 7,
                child: HomePlannedCard(
                  id: 'school',
                  icon: school.iconData,
                  title: school.name,
                  subtitle: school.description,
                  colorTheme: school.colorTheme,
                  imageUrl: _artImage('school') ?? school.imageUrl,
                  glyphSize: 56,
                  onTap: () => _openService(context, school),
                ),
              ),
            ],

          ],
        ),
      ),
    );
  }

  /// The panel's picture for a card that has no catalogue row of its own.
  /// Null when the admin has not chosen one, which leaves the built-in art.
  String? _artImage(String key) {
    final ServiceArtOverride? art = ServiceArtSettings.forKey(key);
    if (art == null || art.imageUrl.isEmpty) return null;
    return ServiceArtSettings.versionedUrl(art.imageUrl);
  }

  /// A tile opens the service's own page — what it is, what it costs and how
  /// that is worked out, what the customer needs, and the button that starts it.
  /// It does not drop the customer into a booking form that asks for money they
  /// were never shown («عايز عند الضغط على اى خدمة تفتح تفاصيلها بالكامل»).
  void _openService(BuildContext context, PlatformService service) {
    context.push(AppRoutes.serviceDetails(service.code));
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
