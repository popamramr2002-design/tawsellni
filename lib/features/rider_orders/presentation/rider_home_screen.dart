import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/entities/service_art_catalog.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/location_permission_dialog.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../market/data/market_zones.dart';
import '../../market/presentation/providers/market_providers.dart';
import '../../wallet/presentation/widgets/payout_prompt.dart';
import '../../../core/cache/app_cache.dart';
import '../../rides/data/ride_zone_settings.dart';
import '../data/booking_rules.dart';
import '../data/platform_services.dart';
import '../data/service_art_settings.dart';
import '../data/vehicle_details.dart';
import '../data/vehicle_options.dart';
import '../domain/entities/ride_request.dart';
import '../domain/entities/service_category.dart';
import '../domain/entities/service_type.dart';
import '../domain/pricing_engine.dart';
import 'providers/order_providers.dart';
import 'widgets/address_picker_sheet.dart';
import 'widgets/booking_summary_card.dart';
import 'widgets/order_widgets.dart';
import 'widgets/route_planner_card.dart';
import 'widgets/trip_review_sheet.dart';
import 'widgets/vehicle_details_sheet.dart';

/// Rider home matching the reference layout: blue header, 9-service grid,
/// current location + destination card, trip mode, notes, search CTA and scheduling.
class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen> {
  bool _locating = false;
  bool _favourite = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybePromptPayout(context, ref, captain: false);
    });
  }

  /// Primary tab currently open on the service strip (داخل المدينة by default).
  String? _activeCategory;

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      const LocationService service = LocationService();
      if (!await ensureLocationAccess(context, service)) return;
      final GeoPoint point = await service.currentPosition();
      ref.read(orderDraftProvider.notifier).setPickup(point);
      if (mounted) {
        showAppSnack(
          context,
          context.l10n.t('homeLocationSet', <String, Object?>{'address': point.address}),
        );
      }
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error, context.l10n), error: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// The single reload path used by pull-to-refresh and every retry button:
  /// the bundled catalog, the live service catalogue and the admin artwork.
  /// Artwork gets a new revision, so images reload even when the stored URL is
  /// unchanged and only its content moved.
  Future<void> _reloadServices() async {
    AppCache.invalidateAll();
    ref.invalidate(serviceTypesProvider);
    await Future.wait(<Future<void>>[
      ServiceArtCatalog.load(),
      ref.read(serviceTypesProvider.future),
      ServiceArtSettings.applyRemote(),
      VehicleOptionsSettings.applyRemote(),
      VehicleDetailsSettings.applyRemote(),
      BookingRules.applyRemote(),
      RideZoneSettings.applyRemote(),
      PlatformServicesCatalog.applyRemote(),
      MarketZones.applyRemote(),
    ]);
    ref.read(catalogRefreshTickProvider.notifier).state++;
    if (mounted) setState(() {});
  }

  Future<void> _pickDestination() async {
    final GeoPoint? picked = await showAddressPicker(context);
    if (picked != null) {
      ref.read(orderDraftProvider.notifier).setDropoff(picked);
    }
  }

  Future<void> _pickPickup() async {
    final GeoPoint? picked = await showAddressPicker(context, isPickup: true);
    if (picked != null) ref.read(orderDraftProvider.notifier).setPickup(picked);
  }

  /// Adds the next extra stop (3rd, 4th …) only when the rider asks for it, so
  /// the card stays a simple launch point + hand-over point until then.
  Future<void> _addStop() async {
    final OrderDraft draft = ref.read(orderDraftProvider);
    if (!draft.canAddStop) {
      showAppSnack(
        context,
        context.l10n.t('homeMaxStops', <String, Object?>{
          'count': BookingRules.maxExtraStops,
        }),
        error: true,
      );
      return;
    }
    final int slot = draft.stops.length + 3;
    final GeoPoint? stop =
        await showAddressPicker(
      context,
      title: context.l10n.t('homeSetStop', <String, Object?>{
        'ordinal': routePointOrdinal(slot),
      }),
    );
    if (stop == null) return;
    final OrderDraftController controller = ref.read(orderDraftProvider.notifier);
    controller.addStop(stop);
    controller.setMode(TripMode.multiStop);
  }

  Future<void> _editStop(int index) async {
    final List<GeoPoint> stops = ref.read(orderDraftProvider).stops;
    if (index < 0 || index >= stops.length) return;
    final GeoPoint? picked = await showAddressPicker(
      context,
      title: context.l10n.t('homeEditStop', <String, Object?>{
        'ordinal': routePointOrdinal(index + 3),
      }),
      initial: stops[index],
    );
    if (picked == null) return;
    ref.read(orderDraftProvider.notifier).replaceStop(index, picked);
  }

  /// Tapping a primary tab opens its vehicle cards. طازة goes to the market.
  void _selectCategory(ServiceCategory category) {
    setState(() => _activeCategory = category.code);
    if (category.opensMarket) {
      context.go(AppRoutes.market);
      return;
    }
    final ServiceType? base = category.base;
    if (base != null) ref.read(orderDraftProvider.notifier).selectService(base);
  }

  /// Validates the one-screen summary, then opens the final review with every
  /// choice the rider made. Submitting from there books the request.
  Future<void> _confirmTrip() async {
    final OrderDraft draft = ref.read(orderDraftProvider);
    final ServiceType? service = draft.service;
    if (service == null || !draft.isReady) {
      showAppSnack(context, context.l10n.t('homePickServiceFirst'), error: true);
      return;
    }
    final String? shipmentError = draft.shipmentDetailsError;
    if (shipmentError != null) {
      showAppSnack(context, shipmentError, error: true);
      return;
    }
    final FareEstimate fare = draft.estimateFor(service)!;
    final double price = draft.riderPrice ?? fare.suggested;
    if (price < service.minFare) {
      showAppSnack(
        context,
        context.l10n.t('homeBelowMinFare', <String, Object?>{
          'fare': service.minFare.toStringAsFixed(0),
        }),
        error: true,
      );
      return;
    }

    final TripReviewResult? result = await showTripReviewSheet(
      context,
      draft: draft,
      service: service,
      fare: fare,
    );
    if (!mounted || result == null) return;
    if (result.openFullDetails) {
      await context.push(AppRoutes.confirmOrder);
      return;
    }
    final RideRequest? request = result.request;
    if (request != null) context.pushReplacement(AppRoutes.offers(request.id));
  }

  Future<void> _pickSchedule() async {
    final DateTime now = DateTime.now();
    final DateTime? day = await showDatePicker(
      context: context,
      initialDate: ref.read(orderDraftProvider).scheduledAt ?? now.add(const Duration(hours: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
      helpText: context.l10n.t('homeRideTime'),
    );
    if (day == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
      helpText: context.l10n.t('homeDeparture'),
    );
    if (time == null || !mounted) return;
    final DateTime scheduled =
        DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (scheduled.isBefore(DateTime.now())) {
      showAppSnack(context, context.l10n.t('homePickFuture'), error: true);
      return;
    }
    ref.read(orderDraftProvider.notifier).setSchedule(scheduled);
    if (mounted) {
      showAppSnack(
        context,
        context.l10n.t('homeScheduleSet', <String, Object?>{
          'time': Dates.dayTime(scheduled),
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final OrderDraft draft = ref.watch(orderDraftProvider);
    final AsyncValue<List<ServiceType>> services = ref.watch(serviceTypesProvider);
    final int cartCount = ref.watch(cartProvider).count;
    final String name = ref.watch(currentUserProvider)?.name ?? '';
    final ServiceType? service = draft.service;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _reloadServices,
          child: ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              _Header(
                name: name,
                address: draft.pickup.address,
                locating: _locating,
                onLocate: _locate,
                onNotifications: () => context.push(AppRoutes.notifications),
                onAvatar: () => context.push(AppRoutes.editProfile),
              ),
              Transform.translate(
                offset: const Offset(0, -18),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Column(
                    children: <Widget>[
                      services.when(
                        loading: () => const SkeletonList(itemCount: 1, height: 108),
                        error: (Object error, StackTrace stack) => ErrorView(
                          message: AppErrors.message(error, context.l10n),
                          onRetry: _reloadServices,
                        ),
                        data: (List<ServiceType> list) {
                          // طازة is offered per region: a pickup outside every
                          // enabled admin region must not show the tab at all.
                          final bool marketAvailable =
                              MarketZones.isAvailableAt(draft.pickup);
                          final List<ServiceCategory> categories =
                              ServiceArtCatalog.isReady
                                  ? buildServiceCategories(list)
                                      .where((ServiceCategory c) =>
                                          !c.opensMarket || marketAvailable)
                                      .toList()
                                  : const <ServiceCategory>[];
                          if (categories.isEmpty) {
                            // A failed catalog read, an empty catalogue and an
                            // empty service list all leave this strip blank, so
                            // they share one visible error instead of silently
                            // dropping the tabs.
                            return ErrorView(
                              message: context.l10n.t(
                                ServiceArtCatalog.loadError != null
                                    ? 'homeCatalogError'
                                    : 'homeNoServices',
                              ),
                              onRetry: _reloadServices,
                            );
                          }
                          final String activeCode =
                              _activeCategory ?? categoryForService(categories, service);
                          final ServiceCategory active = categories.firstWhere(
                            (ServiceCategory c) => c.code == activeCode,
                            orElse: () => categories.first,
                          );
                          final String selectedKey = service == null
                              ? ''
                              : draft.variant == null
                                  ? service.code
                                  : '${service.code}:${draft.variant}';
                          return Column(
                            children: <Widget>[
                              ServiceCategoryTabs(
                                categories: categories,
                                activeCode: active.code,
                                onSelected: _selectCategory,
                              ),
                              if (active.items.isNotEmpty) ...<Widget>[
                                AppSpacing.h8,
                                ServiceItemStrip(
                                  items: active.items,
                                  selectedKey: selectedKey,
                                  onSelected: (ServiceMenuItem item) async {
                                    setState(() => _activeCategory = active.code);
                                    ref.read(orderDraftProvider.notifier).selectService(
                                          item.service,
                                          variant: item.variant,
                                        );
                                    // Tapping a vehicle shows what it can carry
                                    // before the rider commits to the trip.
                                    await showVehicleDetailsSheet(
                                      context,
                                      item: item,
                                      isSelected: true,
                                    );
                                  },
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      AppSpacing.h12,
                      RoutePlannerCard(
                        pickup: draft.pickup.address,
                        dropoff: draft.dropoff?.address,
                        stops: draft.stops,
                        onPickup: _pickPickup,
                        onDropoff: _pickDestination,
                        onEditStop: _editStop,
                        onRemoveStop: (int index) =>
                            ref.read(orderDraftProvider.notifier).removeStop(index),
                        onAddStop: _addStop,
                        onClearDropoff: () => ref.read(orderDraftProvider.notifier).clearDropoff(),
                        onFavourite: () {
                          setState(() => _favourite = !_favourite);
                          showAppSnack(
                            context,
                            context.l10n.t(
                              _favourite ? 'homeFavAdded' : 'homeFavRemoved',
                            ),
                          );
                        },
                        favourite: _favourite,
                      ),
                      AppSpacing.h12,
                      _SchoolPromoCard(onTap: () => context.push(AppRoutes.school)),
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          Text(context.l10n.t('homeTripMode'), style: theme.textTheme.titleSmall),
                          const Spacer(),
                          if (draft.isReady)
                            Text(
                              context.l10n.t('homeDistanceDuration', <String, Object?>{
                                'km': draft.distanceKm.toStringAsFixed(1),
                                'minutes': draft.durationMin.toStringAsFixed(0),
                              }),
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                      AppSpacing.h8,
                      Wrap(
                        spacing: AppSpacing.xs,
                        children: TripMode.values
                            .map(
                              (TripMode mode) => ChoiceChip(
                                label: Text(mode.label),
                                selected: draft.mode == mode,
                                onSelected: (_) async {
                                  if (mode == TripMode.multiStop) await _addStop();
                                  ref.read(orderDraftProvider.notifier).setMode(mode);
                                },
                                labelStyle: theme.textTheme.labelMedium?.copyWith(
                                  color: draft.mode == mode ? Colors.white : theme.colorScheme.onSurface,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      AppSpacing.h12,
                      if (service != null && draft.dropoff != null)
                        BookingSummaryCard(
                          draft: draft,
                          service: service,
                          fare: draft.estimateFor(service)!,
                          price: draft.riderPrice ?? draft.estimateFor(service)!.suggested,
                          onPriceChanged: (double value) {
                            if (value >= service.minFare) {
                              ref.read(orderDraftProvider.notifier).setPrice(value);
                            }
                          },
                          onPickSchedule: _pickSchedule,
                          onClearSchedule: () =>
                              ref.read(orderDraftProvider.notifier).setSchedule(null),
                          onConfirm: _confirmTrip,
                        )
                      else
                        AppCard(
                          color: AppColors.primarySoft,
                          borderColor: AppColors.primarySoft,
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.touch_app_rounded, color: AppColors.primaryDark),
                              AppSpacing.w12,
                              Expanded(
                                child: Text(
                                  context.l10n.t('homePlannerEmpty'),
                                  style: theme.textTheme.labelMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      AppSpacing.h24,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: cartCount == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.go(AppRoutes.market),
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.shopping_bag_rounded),
              label: Text(
                context.l10n.t('homeGroceryCart', <String, Object?>{'count': cartCount}),
              ),
            ),
    );
  }
}

/// Entry point of the monthly school service, next to the normal ride flow.
class _SchoolPromoCard extends StatelessWidget {
  const _SchoolPromoCard({required this.onTap});

  final VoidCallback onTap;

  static const Color _violet = Color(0xFF6C2BD9);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      onTap: onTap,
      color: _violet.withValues(alpha: 0.06),
      borderColor: _violet.withValues(alpha: 0.28),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: _violet,
              borderRadius: AppRadius.mdAll,
            ),
            child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(context.l10n.t('homeSchoolDelivery'), style: theme.textTheme.titleSmall),
                    AppSpacing.w8,
                    StatusBadge(label: context.l10n.t('homeNew'), color: _violet),
                  ],
                ),
                Text(
                  context.l10n.t('homeSchoolDesc'),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_rounded),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.address,
    required this.locating,
    required this.onLocate,
    required this.onNotifications,
    required this.onAvatar,
  });

  final String name;
  final String address;
  final bool locating;
  final VoidCallback onLocate;
  final VoidCallback onNotifications;
  final VoidCallback onAvatar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 34),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              GestureDetector(
                onTap: onAvatar,
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.white.withValues(alpha: 0.25),
                  // A profile without a name (fresh sign-up) used to crash on
                  // `characters.first`; show a neutral avatar instead.
                  child: name.isEmpty
                      ? const Icon(Icons.person_rounded, size: 20, color: Colors.white)
                      : Text(
                          name.characters.first,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name.isEmpty
                          ? context.l10n.t('homeWelcome')
                          : context.l10n.t('homeGreeting', <String, Object?>{'name': name}),
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                    GestureDetector(
                      onTap: onLocate,
                      child: Row(
                        children: <Widget>[
                          const Icon(Icons.location_on_rounded, size: 15, color: Colors.white),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onNotifications,
                icon: const Icon(Icons.notifications_none_rounded, color: Colors.white),
              ),
              IconButton(
                onPressed: locating ? null : onLocate,
                icon: locating
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.gps_fixed_rounded, color: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

