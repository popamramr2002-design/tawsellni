import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/map_canvas.dart';
import '../../../../core/widgets/rating_stars.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../order_call/presentation/order_call_button.dart';
import '../../../order_chat/domain/order_chat_models.dart';
import '../../../order_chat/providers/order_chat_providers.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/trip_ledger.dart';
import '../providers/captain_providers.dart';

/// `/captain/trips/:tripId` — one finished trip, read in full.
///
/// The card on «مشاويري» carried a price, a distance and a date, and opened
/// nothing: a trip he was paid for, that he could not read back. This is that
/// record — where he went, when, what it cost, who it was and what each side
/// said about the other.
///
/// The shape follows the customer's own trip card (`_TripDetailsCard` in the
/// tracking screen): a titled row per fact, icon, label, value, the route
/// first. The same trip should read the same way to both people.
///
/// Every number here is a stored column. Where a column is empty the line says
/// so in its own words — a zero or a dash on this screen would be a number he
/// could take to a complaint desk and lose an argument with.
class CaptainTripDetailsScreen extends ConsumerWidget {
  const CaptainTripDetailsScreen({super.key, required this.tripId});

  static const String screenKey = 'captain-trip-details-screen';

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<Trip?> trip = ref.watch(captainTripProvider(tripId));
    return ServiceScaffold(
      serviceId: 'trips_history',
      isCaptain: true,
      title: l10n.t('tripDetailsTitle'),
      screenKey: const ValueKey<String>(screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('trip-details-refresh'),
          tooltip: l10n.t('tripDetailsRefresh'),
          onPressed: () {
            ref.invalidate(captainTripProvider(tripId));
            ref.invalidate(tripLedgerProvider(tripId));
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: trip.when(
        loading: () => const Padding(
          padding: AppSpacing.page,
          child: SkeletonList(itemCount: 3, height: 130),
        ),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(captainTripProvider(tripId)),
        ),
        data: (Trip? row) => row == null
            ? StateViews.empty(
                title: l10n.t('tripDetailsMissingTitle'),
                message: l10n.t('tripDetailsMissingBody'),
                icon: Icons.receipt_long_outlined,
                actionLabel: l10n.t('back'),
                onAction: () => _back(context),
              )
            : _TripRecord(trip: row),
      ),
    );
  }

  /// Back where he came from; a deep link has no history, so it lands on the
  /// list this record belongs to.
  static void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(AppRoutes.captainTripsHistory);
  }
}

class _TripRecord extends ConsumerWidget {
  const _TripRecord({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<TripLedger> ledger = ref.watch(tripLedgerProvider(trip.id));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(captainTripProvider(trip.id));
        ref.invalidate(tripLedgerProvider(trip.id));
        await ref.read(captainTripProvider(trip.id).future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
        children: <Widget>[
          _HeaderCard(trip: trip),
          AppSpacing.h12,
          _RouteCard(trip: trip),
          AppSpacing.h12,
          _TimesCard(trip: trip),
          AppSpacing.h12,
          _MoneyCard(trip: trip, ledger: ledger),
          AppSpacing.h12,
          _CustomerCard(trip: trip),
          AppSpacing.h12,
          _RatingsCard(trip: trip),
          if (trip.cancelReason != null && trip.cancelReason!.trim().isNotEmpty) ...<Widget>[
            AppSpacing.h12,
            _ReasonCard(
              title: context.l10n.t('tripDetailsCancelReason'),
              body: trip.cancelReason!.trim(),
            ),
          ],
          if (trip.notes != null && trip.notes!.trim().isNotEmpty) ...<Widget>[
            AppSpacing.h12,
            _ReasonCard(
              title: context.l10n.t('tripDetailsOrderNotes'),
              body: trip.notes!.trim(),
            ),
          ],
          AppSpacing.h16,
          // The number support asks for first. Shown whole, because half a uuid
          // is not something anyone can search.
          SelectableText(
            context.l10n.t('tripDetailsTripNumber', <String, Object?>{'id': trip.id}),
            key: const ValueKey<String>('trip-details-id'),
            style: AppTextStyles.caption11(AppColors.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// What the trip was and when it ended: the one line that says "this is the
/// trip you are thinking of".
class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.trip});

  final Trip trip;

  /// A kitchen run names itself; otherwise the service's own name, and «مشوار»
  /// when the request carries none.
  String _kind(AppLocalizations l10n) {
    if (trip.isKitchenDelivery) return l10n.t('tripDetailsKitchenRun');
    final String name = (trip.serviceName ?? '').trim();
    return name.isEmpty ? l10n.t('tripDetailsGenericRun') : name;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final DateTime? at = trip.completedAt ?? trip.acceptedAt;
    final bool cancelled = trip.status == TripStatus.cancelled;
    return AppCard(
      key: const ValueKey<String>('trip-details-header'),
      color: AppColors.primarySoft,
      borderColor: AppColors.primary.withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                trip.isKitchenDelivery
                    ? Icons.restaurant_rounded
                    : Icons.local_taxi_rounded,
                size: 18,
                color: AppColors.primaryDark,
              ),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  _kind(l10n),
                  key: const ValueKey<String>('trip-details-kind'),
                  style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              StatusBadge(
                key: const ValueKey<String>('trip-details-status'),
                label: trip.status.label,
                color: cancelled
                    ? AppColors.danger
                    : trip.status == TripStatus.completed ||
                            trip.status == TripStatus.delivered
                        ? AppColors.primary
                        : AppColors.info,
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            at == null ? l10n.t('tripDetailsNoTime') : Dates.dayTime(at),
            key: const ValueKey<String>('trip-details-when'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Both ends of the trip: where they are on the map, then what they are called.
///
/// The map is the same [MapCanvas] the rest of the app draws — OpenStreetMap
/// tiles, a pin at each end — so a finished trip is looked at the way a live one
/// is. The pins are the coordinates the customer picked when he ordered
/// (`requests.pickup_lat/lng`, `drop_lat/lng`), never a guess from the address
/// text: a trip whose request never got a pin shows the words alone, and the
/// card says so instead of drawing a pin somewhere wrong.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.trip});

  final Trip trip;

  /// The pickup pin, when the request carries a real pair.
  GeoPoint? get _pickupPoint => trip.hasPickupPoint
      ? GeoPoint(
          lat: trip.pickupLat!,
          lng: trip.pickupLng!,
          address: (trip.pickupAddress ?? '').trim(),
        )
      : null;

  /// The destination pin. Absent on a request that only pinned the pickup.
  GeoPoint? get _dropPoint => trip.hasDropPoint
      ? GeoPoint(
          lat: trip.dropLat!,
          lng: trip.dropLng!,
          address: (trip.dropAddress ?? '').trim(),
        )
      : null;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final String pickup = (trip.pickupAddress ?? '').trim();
    final String drop = (trip.dropAddress ?? '').trim();
    final GeoPoint? pickupPoint = _pickupPoint;
    final GeoPoint? dropPoint = _dropPoint;
    return AppCard(
      key: const ValueKey<String>('trip-details-route'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('tripDetailsRoute'), style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          if (pickupPoint != null) ...<Widget>[
            MapCanvas(
              key: const ValueKey<String>('trip-details-map'),
              pickup: pickupPoint,
              dropoff: dropPoint,
              height: 190,
              borderRadius: AppRadius.mdAll,
            ),
            AppSpacing.h12,
          ] else ...<Widget>[
            Text(
              l10n.t('tripDetailsMapMissing'),
              key: const ValueKey<String>('trip-details-map-missing'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h8,
          ],
          EndpointText(
            key: const ValueKey<String>('trip-details-pickup'),
            color: AppColors.accent,
            text: pickup.isEmpty ? l10n.t('tripDetailsPickupMissing') : pickup,
            style: theme.textTheme.bodyMedium,
          ),
          for (final String stop in trip.stops) ...<Widget>[
            const Divider(height: AppSpacing.s20),
            EndpointText(
              color: AppColors.info,
              text: stop,
              icon: Icons.pin_drop_rounded,
              style: theme.textTheme.bodySmall,
            ),
          ],
          const Divider(height: AppSpacing.s20),
          EndpointText(
            key: const ValueKey<String>('trip-details-drop'),
            color: AppColors.danger,
            text: drop.isEmpty ? l10n.t('tripDetailsDropMissing') : drop,
            style: theme.textTheme.bodyMedium,
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            icon: Icons.route_rounded,
            label: l10n.t('tripDetailsDistance'),
            value: trip.distanceKm > 0
                ? l10n.t('unitKm', <String, Object?>{'value': trip.distanceKm.fmt(1)})
                : l10n.t('tripDetailsNotRecordedF'),
          ),
        ],
      ),
    );
  }
}

/// When it started, when it ended, and how long that was.
class _TimesCard extends StatelessWidget {
  const _TimesCard({required this.trip});

  final Trip trip;

  /// The real duration: from the moment the trip started to the moment it
  /// ended. Null when either end is missing, which is a fact about the record
  /// and not a zero.
  ///
  /// `trips.duration_min` is deliberately not used here: that is the duration
  /// the price was calculated on, and printing an estimate under «كم استغرقت»
  /// would be a different number wearing the same words.
  int? get _actualMinutes {
    final DateTime? start = trip.startedAt;
    final DateTime? end = trip.completedAt;
    if (start == null || end == null) return null;
    final int minutes = end.difference(start).inMinutes;
    return minutes < 0 ? null : minutes;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final int? minutes = _actualMinutes;
    return AppCard(
      key: const ValueKey<String>('trip-details-times'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('tripDetailsTime'), style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          InfoRow(
            icon: Icons.assignment_turned_in_outlined,
            label: l10n.t('tripDetailsAccepted'),
            value: trip.acceptedAt == null
                ? l10n.t('tripDetailsNotRecordedM')
                : Dates.full(trip.acceptedAt!),
          ),
          InfoRow(
            icon: Icons.play_circle_outline_rounded,
            label: l10n.t('tripDetailsStarted'),
            value: trip.startedAt == null
                ? l10n.t('tripDetailsNotRecordedF')
                : Dates.full(trip.startedAt!),
          ),
          InfoRow(
            icon: Icons.flag_outlined,
            label: l10n.t('tripDetailsFinished'),
            value: trip.completedAt == null
                ? l10n.t('tripDetailsNotRecordedF')
                : Dates.full(trip.completedAt!),
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            key: const ValueKey<String>('trip-details-duration'),
            icon: Icons.timer_outlined,
            label: l10n.t('tripDetailsDuration'),
            value: minutes == null ? l10n.t('tripDetailsNotRecordedF') : Dates.eta(minutes),
          ),
        ],
      ),
    );
  }
}

/// The fare, the commission, and what actually reached him — the last of the
/// three read from the ledger, not computed from the other two.
class _MoneyCard extends StatelessWidget {
  const _MoneyCard({required this.trip, required this.ledger});

  final Trip trip;
  final AsyncValue<TripLedger> ledger;

  String _paymentLabel(AppLocalizations l10n) {
    switch ((trip.paymentMethod ?? '').trim()) {
      case 'cash':
        return l10n.t('tripDetailsPayCash');
      case 'wallet':
        return l10n.t('tripDetailsPayWallet');
      case 'card':
        return l10n.t('tripDetailsPayCard');
      case '':
        return l10n.t('tripDetailsNotRecordedF');
      default:
        return trip.paymentMethod!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final TripLedger? book = ledger.valueOrNull;
    final bool fareKnown = trip.finalPrice > 0;

    // The commission the money actually took: the ledger row when it exists,
    // the trip's own column when it does not.
    double? commission;
    if (book != null && book.hasRows) {
      commission = book.commission;
    } else if (trip.commissionAmount > 0) {
      commission = trip.commissionAmount;
    }

    // The earning: the ledger row is the record; with no row, two stored
    // numbers still answer it — a commission that was charged proves the trip
    // was settled, so fare minus commission is what he kept.
    double? net;
    bool netMoved = false;
    if (book != null && book.net != null) {
      net = book.net;
      netMoved = book.netMovedBalance;
    } else if (fareKnown && commission != null && commission > 0) {
      net = trip.finalPrice - commission;
    }

    final String note;
    if (!fareKnown) {
      note = l10n.t('tripDetailsMoneyNoFare');
    } else if (net != null) {
      note = netMoved
          ? l10n.t('tripDetailsNetInWallet')
          : l10n.t('tripDetailsNetInHand');
    } else if (book != null && book.isEmpty) {
      note = l10n.t('tripDetailsNetUnrecorded');
    } else if (book != null && !book.read) {
      note = l10n.t('tripDetailsLedgerUnreadable');
    } else if (ledger.hasError) {
      note = l10n.t('tripDetailsLedgerUnreadable');
    } else {
      note = l10n.t('tripDetailsLedgerLoading');
    }

    return AppCard(
      key: const ValueKey<String>('trip-details-money'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('tripDetailsMoney'), style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          InfoRow(
            key: const ValueKey<String>('trip-details-fare'),
            label: l10n.t('tripDetailsFare'),
            value: fareKnown ? Money.format(trip.finalPrice) : l10n.t('tripDetailsNotRecordedF'),
          ),
          InfoRow(
            key: const ValueKey<String>('trip-details-commission'),
            label: trip.commissionRate > 0
                ? l10n.t('tripDetailsCommissionWithRate',
                    <String, Object?>{'rate': trip.commissionRate.fmt(0)})
                : l10n.t('tripDetailsCommission'),
            value: commission == null
                ? l10n.t('tripDetailsNotRecordedF')
                : Money.format(commission),
          ),
          InfoRow(
            key: const ValueKey<String>('trip-details-net'),
            label: l10n.t('tripDetailsNet'),
            value: net == null ? l10n.t('tripDetailsNotRecordedM') : Money.format(net),
            valueColor: net == null ? AppColors.textSecondary : AppColors.primaryDark,
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            key: const ValueKey<String>('trip-details-payment'),
            icon: Icons.payments_outlined,
            label: l10n.t('tripDetailsPayment'),
            value: _paymentLabel(l10n),
          ),
          AppSpacing.h4,
          Text(
            note,
            key: const ValueKey<String>('trip-details-money-note'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Who he carried.
///
/// The number is deliberately absent. Every other order screen stopped printing
/// phone numbers and put the in-app call in their place, because the call hides
/// both sides' numbers; a record that printed one would hand a captain a
/// customer's number to keep, on the one screen he can come back to forever.
/// When the call cannot be placed — no parties on this order — the block shows
/// the name and nothing rather than falling back to the number.
class _CustomerCard extends ConsumerWidget {
  const _CustomerCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    final String name = (trip.riderName ?? '').trim();
    final double? average = trip.riderAverageRating;
    final OrderChatOrder order =
        OrderChatOrder(kind: OrderChatKind.ride, orderId: trip.requestId);
    final List<OrderChatParty> parties =
        ref.watch(orderChatPartiesProvider(order)).valueOrNull ?? const <OrderChatParty>[];
    final bool callable =
        parties.any((OrderChatParty party) => party.role == OrderChatRole.customer);
    return AppCard(
      key: const ValueKey<String>('trip-details-customer'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('tripDetailsCustomer'), style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  name.isEmpty ? '؟' : name.characters.first,
                  style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name.isEmpty ? l10n.t('tripDetailsNameMissing') : name,
                      key: const ValueKey<String>('trip-details-customer-name'),
                      style: AppTextStyles.body13Strong(),
                    ),
                    if (average != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.s2),
                        child: Text(
                          l10n.t('tripDetailsCustomerRating', <String, Object?>{
                            'rating': average.fmt(1),
                            'max': Numbers.number(5),
                          }),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
              if (callable)
                OrderCallButton(
                  key: const ValueKey<String>('trip-details-call'),
                  kind: OrderChatKind.ride,
                  orderId: trip.requestId,
                  peerRole: OrderChatRole.customer,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The one rating this screen may show: his own.
///
/// `rider_rating` is the star the **customer** gave (on this captain) and
/// `captain_rating` is the star the **captain** gave; `rate_trip` writes them
/// the other way round from how they read. Until 20270310 both were printed
/// here, which handed him the customer's verdict on him the moment it was
/// written.
///
/// A rating is blind now. His half stays, because a man is allowed to read what
/// he wrote — and it is read from his own `ratings` row (`rating:ratings(...)`
/// on the trip select), which the read policy limits to the author, so the
/// embed cannot carry the customer's verdict on him. The trip row itself holds
/// only `captain_rated`, a boolean (20270356). The customer's half is gone
/// twice over: the repository never selects `rider_rating`, and the star no
/// longer lives on the row at all.
class _RatingsCard extends StatelessWidget {
  const _RatingsCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('trip-details-ratings'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.t('tripDetailsRatings'), style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          _ratingRow(
            context,
            theme,
            key: const ValueKey<String>('trip-details-rating-given'),
            label: l10n.t('tripDetailsRatingGiven'),
            stars: trip.myRatingStars,
            missing: l10n.t('tripDetailsNotRatedByYou'),
          ),
          AppSpacing.h8,
          Text(
            l10n.t('tripDetailsRatingsBlind'),
            key: const ValueKey<String>('trip-details-ratings-blind'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _ratingRow(
    BuildContext context,
    ThemeData theme, {
    required Key key,
    required String label,
    required int? stars,
    required String missing,
  }) {
    return Row(
      key: key,
      children: <Widget>[
        Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
        if (stars == null)
          Flexible(
            child: Text(
              missing,
              textAlign: TextAlign.end,
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          )
        else ...<Widget>[
          RatingStars(rating: stars.toDouble(), size: 16),
          AppSpacing.w8,
          Text(
            context.l10n.t('tripDetailsOutOfFive', <String, Object?>{
              'stars': stars.fmt(0),
              'max': Numbers.number(5),
            }),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
        ],
      ],
    );
  }
}

/// A block of free text the record carries: a cancel reason, or the note the
/// customer left with the order.
class _ReasonCard extends StatelessWidget {
  const _ReasonCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          Text(body, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
