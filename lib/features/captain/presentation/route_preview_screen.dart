import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../../core/services/location_service.dart' show distanceBetween;
import '../../rider_orders/data/negotiation_settings.dart';
import '../domain/commission.dart';
import '../../rider_orders/domain/entities/request_kind.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../domain/entities/captain_models.dart';
import 'providers/captain_providers.dart';
import '../../../core/format/numbers.dart';

/// Full-screen route preview before accepting or bidding, matching the reference.
class RoutePreviewScreen extends ConsumerStatefulWidget {
  const RoutePreviewScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends ConsumerState<RoutePreviewScreen> {
  bool _busy = false;

  Future<void> _bid(RideRequest request) async {
    // Bounds come from the catalogue fare, not from the rider's own price: the
    // admin's window is a percentage of what the trip costs (migration 0072).
    final double catalogue =
        request.suggestedPrice > 0 ? request.suggestedPrice : request.offeredPrice;
    final double? price = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => _BidSheet(
        catalogue: catalogue,
        riderPrice: request.offeredPrice,
      ),
    );
    if (price == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(captainRepositoryProvider).submitOffer(
            requestId: request.id,
            price: price,
          );
      if (!mounted) return;
      showAppSnack(context, context.l10n.t('routeBidSent'));
      context.pop();
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hands the pickup point to the device's map app for turn-by-turn navigation.
  Future<void> _openPickupInMaps(RideRequest request) async {
    final Uri uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination='
      '${request.pickup.lat},${request.pickup.lng}',
    );
    try {
      final bool opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        showAppSnack(context, context.l10n.t('routeMapsFailed'), error: true);
      }
    } catch (_) {
      if (mounted) showAppSnack(context, context.l10n.t('routeMapsFailed'), error: true);
    }
  }

  Future<void> _accept(RideRequest request) async {
    final CaptainProfile? me = ref.read(captainProfileProvider).valueOrNull;
    final bool hasVerifiedVehicle = (me?.vehicle?.verified ?? false) ||
        (me?.vehicles.any((VehicleInfo v) => v.verified) ?? false);
    if (!hasVerifiedVehicle) {
      if (!mounted) return;
      showAppSnack(
        context,
        context.l10n.t('routeAddVehicleFirst'),
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final trip = await ref.read(captainRepositoryProvider).acceptRequest(request.id);
      ref.invalidate(activeTripProvider);
      ref.invalidate(nearbyRequestsProvider);
      if (!mounted) return;
      context.pushReplacement(AppRoutes.captainTrip(trip.id));
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<RideRequest?> request = ref.watch(requestByIdProvider(widget.requestId));
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppPageBar(
        title: context.l10n.t('routeOrderDetails'),
        fallbackLocation: AppRoutes.captainHome,
      ),
      backgroundColor: AppColors.background,
      body: request.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(requestByIdProvider(widget.requestId)),
        ),
        data: (RideRequest? r) {
          if (r == null) {
            return StateViews.empty(
              title: context.l10n.t('routeOrderUnavailable'),
              message: context.l10n.t('routeOrderUnavailableWhy'),
              icon: Icons.info_outline_rounded,
              actionLabel: context.l10n.t('routeBack'),
              onAction: () => context.pop(),
            );
          }
          // What he is being asked to carry decides the card: a kitchen order
          // is not a ride with different words on it.
          final RequestKind kind = r.kind;
          // Two distances, two meanings: how far he must ride to reach the
          // pickup, and how long the paid trip is. The screen was printing the
          // trip's length under both labels, so a card said «يبعد عنك 4.2» and
          // «طول الرحلة 4.2» — one number wearing two names.
          final CaptainProfile? me = ref.watch(captainProfileProvider).valueOrNull;
          final double? fromCaptainKm = (me?.lat == null || me?.lng == null)
              ? null
              : distanceBetween(
                  GeoPoint(lat: me!.lat!, lng: me.lng!, address: ''),
                  r.pickup,
                );
          return Column(
            children: <Widget>[
              // No coordinate, no map. A grey grid where a destination should be
              // reads as a failure and costs the top half of the screen; the
              // address, the distance and the way to reach the customer are what
              // he needs, so they take the space instead.
              if (!r.hasDropoffPin)
                _NoPinHeader(request: r)
              else
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.42,
                child: Stack(
                  children: <Widget>[
                    MapCanvas(pickup: r.pickup, dropoff: r.dropoff, height: double.infinity),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Row(
                          children: <Widget>[
                            MapCircleButton(
                              icon: Icons.close_rounded,
                              tooltip: context.l10n.t('routeClose'),
                              onTap: () => context.canPop()
                                  ? context.pop()
                                  : context.go(AppRoutes.captainHome),
                            ),
                            const Spacer(),
                            MapCircleButton(
                              icon: Icons.my_location_rounded,
                              tooltip: context.l10n.t('routeDirectionsToPickup'),
                              onTap: () => _openPickupInMaps(r),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                // The sheet rides up over the map by 22px. `Transform.translate`
                // rather than a negative margin: a negative margin trips an
                // assertion in debug builds, which is why this screen had never
                // been rendered in a test.
                child: Transform.translate(
                  // The sheet only rides up over a map. Over the no-pin header
                  // it would cut the address line in half.
                  offset: Offset(0, r.hasDropoffPin ? -22 : 0),
                  child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s6, AppSpacing.md, AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  child: SingleChildScrollView(
                    // The last control sits above the sticky accept bar; without
                    // this it scrolls under it and is drawn cut in half.
                    padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SheetHandle(),
                        Text(
                          switch (kind) {
                            RequestKind.ride => context.l10n.t('routeRidePath'),
                            RequestKind.shipment => context.l10n.t('routeShipmentDetails'),
                            RequestKind.kitchen => context.l10n.t('requestKindKitchen'),
                          },
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          kind.isKitchen
                              ? context.l10n.t('routeKitchenToDoor')
                              : (r.serviceName.isEmpty ? context.l10n.t('captainGeneralDelivery') : 'توصيله ${r.serviceName}'),
                          style: theme.textTheme.labelSmall,
                        ),
                        AppSpacing.h12,
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: <Widget>[
                            if (fromCaptainKm != null)
                              _chip(theme, Icons.near_me_rounded,
                                  'يبعد عنك ${fromCaptainKm.fmt(1)} كم'),
                            // A trip of 0.0 km is a distance nobody measured, not
                            // a trip of no length: printing it tells him the order
                            // is broken and gives him nothing to do about it.
                            if (r.distanceKm > 0)
                              _chip(theme, Icons.route_rounded, 'طول الرحلة ${r.distanceKm.fmt(1)} كم'),
                            _chip(theme, Icons.schedule_rounded, Dates.relative(r.createdAt)),
                          ],
                        ),
                        AppSpacing.h12,
                        AppCard(
                          child: Column(
                            children: <Widget>[
                              EndpointText(color: AppColors.accent, text: r.pickup.address),
                              const Divider(height: 18),
                              EndpointText(
                                color: AppColors.danger,
                                text: r.hasDropoffPin
                                    ? r.dropoff!.address
                                    : (r.dropoff?.address.trim().isNotEmpty ?? false)
                                        ? r.dropoff!.address
                                        : context.l10n.t('captainAddressMissing'),
                              ),
                              if (!r.hasDropoffPin) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.wrong_location_rounded,
                                        size: 16, color: AppColors.danger),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        '${context.l10n.t('routeAddressNotOnMap')} '
                                        '${context.l10n.t('routeAddressNotOnMapSecond')}',
                                        key: const ValueKey<String>('request-no-pin-warning'),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: AppColors.danger),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (kind.isKitchen && r.dueAmount != null) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.payments_rounded, size: 16, color: AppColors.primary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        r.paidInFull
                                            ? 'مدفوع بالكامل — مفيش كاش على الباب'
                                            : 'مدفوع أونلاين ${(r.paidAmount ?? 0).fmt(0)} ج.م من '
                                                '${(r.orderTotal ?? 0).fmt(0)} — الباقي كاش عند التسليم',
                                        key: const ValueKey<String>('request-paid-line'),
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (kind.isKitchen && (r.itemsSummary ?? '').trim().isNotEmpty) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.restaurant_rounded, size: 16, color: AppColors.primary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        'اللي هتحمله: ${r.itemsSummary}',
                                        key: const ValueKey<String>('request-items'),
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (r.notes != null && r.notes!.isNotEmpty) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.sticky_note_2_outlined, size: 16, color: AppColors.textSecondary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        'ملاحظات: ${r.notes!}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (r.scheduledAt != null) ...<Widget>[
                                const Divider(height: 18),
                                Row(
                                  children: <Widget>[
                                    Icon(Icons.calendar_month_rounded, size: 16, color: AppColors.primary),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        'مجدولة: ${Dates.dayTime(r.scheduledAt!)}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (!kind.isKitchen) ...<Widget>[
                          AppSpacing.h12,
                          _OfferBreakdown(request: r),
                        ],
                        AppSpacing.h12,
                        // Negotiation off → accept or leave; no bid action.
                        if (NegotiationSettings.enabled) ...<Widget>[
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _bid(r),
                            icon: const Icon(Icons.gavel_rounded, size: 18),
                            label: Text(context.l10n.t('captainQuoteYourPrice')),
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
                  ),
                ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                  child: Row(
                    children: <Widget>[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          // A kitchen order is settled at the door: part was paid
                          // online, the rest is cash in his hand. One number
                          // labelled as the whole thing is the ambiguity that
                          // costs him money, so both halves are named.
                          Text(
                            kind.isKitchen && r.dueAmount != null
                                ? (r.paidInFull ? context.l10n.t('receiptStatusPaid') : '${r.dueAmount!.fmt(0)} ج.م')
                                : '${r.offeredPrice.fmt(0)} ج.م',
                            key: const ValueKey<String>('request-money'),
                            style: theme.textTheme.headlineSmall?.copyWith(color: AppColors.primaryDark),
                          ),
                          Text(
                            // Short on purpose: this line shares the sticky bar
                            // with the accept button, and the paid half is
                            // written in full inside the card above.
                            kind.isKitchen && r.dueAmount != null
                                ? (r.paidInFull ? context.l10n.t('receiptStatusPaid') : context.l10n.t('captainCollectFromCustomerShort'))
                                : kind.priceLabel(context.l10n),
                            key: const ValueKey<String>('request-money-label'),
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                      AppSpacing.w16,
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : () => _accept(r),
                          icon: const Icon(Icons.check_rounded),
                          label: Text(
                            _busy
                                ? context.l10n.t('routeAccepting')
                                : switch (kind) {
                                    RequestKind.ride => context.l10n.t('routeAccept'),
                                    RequestKind.shipment => context.l10n.t('captainShipAccept'),
                                    RequestKind.kitchen => context.l10n.t('routeAcceptOrder'),
                                  },
                          ),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: AppColors.primary),
            AppSpacing.w4,
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      );
}

/// What stands in place of the map when the customer's address has no pin.
class _NoPinHeader extends StatelessWidget {
  const _NoPinHeader({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String address = request.dropoff?.address.trim() ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.md),
      color: AppColors.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              MapCircleButton(
                icon: Icons.close_rounded,
                tooltip: context.l10n.t('routeClose'),
                onTap: () => context.canPop() ? context.pop() : context.go(AppRoutes.captainHome),
              ),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  context.l10n.t('routeNoMapPoint'),
                  key: const ValueKey<String>('request-no-map-title'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Icon(Icons.place_rounded, size: 16, color: AppColors.danger),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  address.isEmpty ? context.l10n.t('captainAddressMissing') : address,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              if (request.distanceKm > 0)
                Text('${request.distanceKm.fmt(1)} كم', style: theme.textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}

class _BidSheet extends StatefulWidget {
  const _BidSheet({required this.catalogue, required this.riderPrice});

  /// The catalogue fare the admin's window is a percentage of.
  final double catalogue;

  /// What the rider asked for; the sheet opens there.
  final double riderPrice;

  @override
  State<_BidSheet> createState() => _BidSheetState();
}

class _BidSheetState extends State<_BidSheet> {
  late final double _min = NegotiationSettings.minPriceFor(widget.catalogue);
  late final double _max = NegotiationSettings.maxPriceFor(widget.catalogue);
  late double _price = NegotiationSettings.clamp(widget.riderPrice, widget.catalogue);

  /// A window of one value has nothing to slide; the server pins it anyway.
  bool get _slidable => _max > _min;

  void _set(double value) => setState(
        () => _price = value.clamp(_min, _max).toDouble(),
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: AppSpacing.sheet,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(context.l10n.t('captainQuoteYourPrice'), style: theme.textTheme.titleLarge),
              AppSpacing.h8,
                             Text(
                'سعر الراكب ${Money.format(widget.riderPrice)} — اقترح السعر اللي يناسبك.',
                style: theme.textTheme.bodySmall,
              ),
              AppSpacing.h4,
              Text(
                context.l10n.t('negotiationRange', <String, Object?>{
                  'min': Money.format(_min, withCurrency: false),
                  'max': Money.format(_max, withCurrency: false),
                }),
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.h16,
              Text(
                Money.format(_price),
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall?.copyWith(color: AppColors.primaryDark),
              ),
              if (_slidable)
                Slider(
                  value: _price,
                  min: _min,
                  max: _max,
                  divisions: 20,
                  label: Money.format(_price, withCurrency: false),
                  onChanged: (double value) =>
                      _set(double.parse(value.toStringAsFixed(0))), // format-ok: rounding a slider value, not printing it
                ),
              Wrap(
                spacing: AppSpacing.xs,
                children: <double>[-5, 0, 5, 10]
                    .map(
                      (double delta) => ActionChip(
                        label: Text(
                          delta == 0 ? context.l10n.t('routeSamePrice') : '${delta > 0 ? '+' : ''}${delta.fmt(0)} ج.م',
                        ),
                        onPressed: () => _set(widget.riderPrice + delta),
                      ),
                    )
                    .toList(),
              ),
              AppSpacing.h24,
              AppButton(
                label: context.l10n.t('routeSendBid'),
                icon: Icons.send_rounded,
                onPressed: () => Navigator.of(context).pop(double.parse(_price.toStringAsFixed(2))), // format-ok: rounding the returned value, not printing it
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfferBreakdown extends ConsumerWidget {
  const _OfferBreakdown({required this.request});

  final RideRequest request;

  @override
  Widget build(BuildContext context, WidgetRef widgetRef) {
    final CaptainProfile? me = widgetRef.watch(captainProfileProvider).valueOrNull;
    final ThemeData theme = Theme.of(context);
    final double total = request.offeredPrice;
    // The same calculator every other captain screen prints from, so the rate
    // here is the rate the money charges: an admin's override lands on this
    // screen too instead of showing the settings row and contradicting the
    // receipt.
    final CommissionBreakdown breakdown = widgetRef
        .watch(commissionCalculatorProvider)
        .breakdown(price: total, level: me?.level);
    final double rate = breakdown.ratePercent;
    // One precision for the three lines, so what he reads adds up: 75 − 2 = 73
    // was on this card while the net said 74.
    final ({String total, String commission, String net}) money = moneyLines(breakdown);
    final double pricePerKm = request.distanceKm > 0 ? total / request.distanceKm : 0;
    double? distanceToPickup;
    if (me?.lat != null && me?.lng != null) {
      distanceToPickup = distanceBetween(
        GeoPoint(lat: me!.lat!, lng: me.lng!, address: ''),
        request.pickup,
      );
    }
    final DateTime expiry = request.createdAt.add(const Duration(minutes: 30));
    final String payment = request.paymentMethod == 'cash'
        ? context.l10n.t('routePayCash')
        : request.paymentMethod == 'wallet'
            ? context.l10n.t('routePayWallet')
            : request.paymentMethod == 'card'
                ? context.l10n.t('routePayCard')
                : request.paymentMethod;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(context.l10n.t('routeOfferDetails'), style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          _row(theme, context.l10n.t('receiptTotal'), '${money.total} ج.م'),
          _row(theme, context.l10n.t('routeCommissionRate'), '${rate.fmt(1)} %'),
          _row(theme, context.l10n.t('routeCommissionAmount'), '${money.commission} ج.م'),
          // «كابتن» everywhere else in the app; one screen calling him «سائق»
          // reads like a different product.
          _row(theme, context.l10n.t('routeCaptainNet'), '${money.net} ج.م'),
          _row(theme, context.l10n.t('routePricePerKm'), '${pricePerKm.fmt(0)} ج.م/كم'),
          _row(theme, context.l10n.t('routeDistanceToPickup'),
              distanceToPickup == null ? '—' : '${distanceToPickup.fmt(1)} كم'),
          _row(theme, context.l10n.t('routeTripDistance'), '${request.distanceKm.fmt(1)} كم'),
          _row(theme, context.l10n.t('routeCustomerRating'), '${request.riderRating.fmt(1)} ★'),
          _row(theme, context.l10n.t('routePaymentMethod'), payment),
          _row(theme, context.l10n.t('routeOfferEnds'), '${expiry.hour.toString().padLeft(2, '0')}:${expiry.minute.toString().padLeft(2, '0')}'),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
            Text(value, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
