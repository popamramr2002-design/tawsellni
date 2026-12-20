import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../features/auth/domain/entities/app_user.dart';
import '../../../features/auth/presentation/providers/auth_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/map_canvas.dart';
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
import '../../rides/providers/ride_providers.dart' show pricingRulesProvider;
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';

/// `/home` — the service hub.
///
/// The cards come from the admin-managed `services` table (`PlatformServicesCatalog`),
/// so hiding or adding a service in the dashboard changes this screen without an
/// app release. «توصيل» opens the passenger ride flow; other known codes open
/// their own screen, and a new code opens its own placeholder.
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
    final theme = Theme.of(context);
    ref.watch(platformServicesVersionProvider);
    final List<PlatformService> services = PlatformServicesCatalog.active;
    final List<PlatformService> gridServices =
        services.where((PlatformService service) => !service.isSchool).toList();
    final bool schoolActive = services.any((PlatformService service) => service.isSchool);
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
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: AppSpacing.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _HomeGreeting(user: ref.watch(currentUserProvider)),
                AppSpacing.h8,
                _HomeSearchBar(onTap: () => context.push(AppRoutes.ride)),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _reload(ref),
              child: ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  const MapCanvas(
              key: ValueKey<String>('home-map'),
              height: 180,
              interactive: true,
            ),
            AppSpacing.h12,
            Row(
              children: <Widget>[
                Expanded(
                  child: AppCard(
                    onTap: () => context.push(AppRoutes.rideIntra),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.trip_origin_rounded, color: AppColors.primary),
                        AppSpacing.w8,
                        Expanded(child: Text(l10n.t('rideFrom'), style: theme.textTheme.bodyMedium)),
                      ],
                    ),
                  ),
                ),
                AppSpacing.w8,
                Expanded(
                  child: AppCard(
                    onTap: () => context.push(AppRoutes.rideInter),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.place_rounded, color: AppColors.danger),
                        AppSpacing.w8,
                        Expanded(child: Text(l10n.t('rideTo'), style: theme.textTheme.bodyMedium)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            if (active != null) ...<Widget>[
              _ActiveOrderCard(request: active),
              AppSpacing.h16,
            ],
            AppSpacing.h16,
            Text(l10n.t('homeChooseService'), style: theme.textTheme.titleSmall),
            AppSpacing.h12,
            if (gridServices.isEmpty)
              AppCard(
                key: const ValueKey<String>('home-no-services'),
                color: AppColors.primarySoft,
                borderColor: AppColors.primarySoft,
                child: Text(
                  'لا توجد خدمات مفعّلة حاليًا.',
                  style: theme.textTheme.bodySmall,
                ),
              )
            else
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                childAspectRatio: 1.12,
                mainAxisSpacing: AppSpacing.s12,
                crossAxisSpacing: AppSpacing.s12,
                children: <Widget>[
                  for (final PlatformService service in gridServices)
                    _ServiceTile(
                      id: service.code == 'ride' ? 'delivery' : service.code,
                      icon: service.iconData,
                      title: service.name,
                      subtitle: service.description,
                      colorTheme: service.colorTheme,
                      imageUrl: service.imageUrl,
                      imagePosition: service.imagePosition,
                      onTap: () => _openService(context, service),
                    ),
                ],
              ),
            if (schoolActive) ...<Widget>[
              AppSpacing.h16,
              _SchoolCard(onTap: () => context.push(AppRoutes.school)),
            ],
            AppSpacing.h16,
            AppCard(
              child: ListTile(
                leading: Icon(Icons.person_add_alt_1_rounded, color: AppColors.primary),
                title: Text(l10n.t('guestSectionTitle'), style: theme.textTheme.bodyMedium),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => context.push(AppRoutes.rideGuest),
              ),
            ),
            AppSpacing.h12,
            AppCard(
              key: const ValueKey<String>('home-safety-centre'),
              child: ListTile(
                leading: Icon(Icons.shield_outlined, color: AppColors.primary),
                title: Text(l10n.t('safetyAndPrivacy'), style: theme.textTheme.bodyMedium),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => context.pushSafetySettings(),
              ),
            ),
            AppSpacing.h24,
          ],
        ),
      ),
    ),
  ],
  ),
      floatingActionButton: null,
    );
  }

  void _openService(BuildContext context, PlatformService service) {
    if (service.code == 'ride') {
      // «الركاب» opens «خارج المدينة»: that screen is the outside-city
      // product (بين الأحياء / بين المحافظات) and shows its own vehicle list.
      context.push(AppRoutes.rideInter);
    } else if (service.code == 'ship') {
      context.push(AppRoutes.ship);
    } else if (service.code == 'delivery_agent') {
      context.push(AppRoutes.deliveryAgent);
    } else if (service.code == 'grocery') {
      context.push(AppRoutes.market);
    } else if (service.code == 'school') {
      context.push(AppRoutes.school);
    } else {
      context.push(AppRoutes.platformService(service.code));
    }
  }
}

/// AlDodii-style greeting header: "مساء الخير يا <name>".
class _HomeGreeting extends StatelessWidget {
  const _HomeGreeting({required this.user});

  final AppUser? user;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final String name = (user?.name ?? '').trim();
    final String greeting =
        l10n.t('homeGreeting', <String, Object?>{'name': name}).trim();
    return Text(
      greeting,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

/// AlDodii-style pill search bar.
class _HomeSearchBar extends StatelessWidget {
  const _HomeSearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.search_rounded, color: AppColors.textSecondary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('homeSearchPlaceholder'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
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

/// One service card. `home-card-<id>` is the test/preview key.
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colorTheme,
    this.imageUrl,
    this.imagePosition = 'background',
    required this.onTap,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String colorTheme;
  final String? imageUrl;
  final String imagePosition;
  final VoidCallback onTap;

  Color get _color {
    final String cleaned = colorTheme.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return AppColors.primary;
    final int? value = int.tryParse(cleaned, radix: 16);
    if (value == null) return AppColors.primary;
    return Color(0xFF000000 | value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color color = _color;
    final bool hasImage = imageUrl != null && imageUrl!.trim().isNotEmpty;

    Widget content = Padding(
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const Spacer(),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
          ),
        ],
      ),
    );

    if (hasImage && (imagePosition == 'top' || imagePosition == 'left' || imagePosition == 'right')) {
      final Widget image = ClipRRect(
        borderRadius: AppRadius.mdAll,
        child: CachedNetworkImage(
          imageUrl: imageUrl!,
          height: imagePosition == 'top' ? 64 : 48,
          width: imagePosition == 'top' ? double.infinity : 48,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => const SizedBox.shrink(),
        ),
      );
      if (imagePosition == 'top') {
        content = Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              image,
              AppSpacing.h8,
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              AppSpacing.h8,
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
              ),
            ],
          ),
        );
      } else {
        content = Padding(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (imagePosition == 'left') ...<Widget>[image, AppSpacing.w12],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: AppRadius.mdAll,
                      ),
                      child: Icon(icon, color: Colors.white, size: 20),
                    ),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              if (imagePosition == 'right') ...<Widget>[AppSpacing.w12, image],
            ],
          ),
        );
      }
    }

    return Material(
      color: color,
      borderRadius: AppRadius.lgAll,
      elevation: 2,
      child: InkWell(
        key: ValueKey<String>('home-card-$id'),
        borderRadius: AppRadius.lgAll,
        onTap: onTap,
        child: Stack(
          children: <Widget>[
            if (hasImage && imagePosition == 'background')
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: AppRadius.lgAll,
                  child: Opacity(
                    opacity: 0.25,
                    child: CachedNetworkImage(
                      imageUrl: imageUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            content,
          ],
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
