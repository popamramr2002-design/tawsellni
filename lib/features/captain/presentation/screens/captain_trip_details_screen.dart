import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/rating_stars.dart';
import '../../../navigation/widgets/service_scaffold.dart';
import '../../../order_call/presentation/order_call_button.dart';
import '../../../order_chat/domain/order_chat_models.dart';
import '../../../order_chat/providers/order_chat_providers.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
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
    final AsyncValue<Trip?> trip = ref.watch(captainTripProvider(tripId));
    return ServiceScaffold(
      serviceId: 'trips_history',
      isCaptain: true,
      title: 'تفاصيل الرحلة',
      screenKey: const ValueKey<String>(screenKey),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('trip-details-refresh'),
          tooltip: 'تحديث',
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
                title: 'الرحلة مش موجودة',
                message: 'ممكن تكون رحلة مش بتاعتك، أو الرابط قديم.',
                icon: Icons.receipt_long_outlined,
                actionLabel: 'رجوع',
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
            _ReasonCard(title: 'سبب الإلغاء', body: trip.cancelReason!.trim()),
          ],
          if (trip.notes != null && trip.notes!.trim().isNotEmpty) ...<Widget>[
            AppSpacing.h12,
            _ReasonCard(title: 'ملاحظات الطلب', body: trip.notes!.trim()),
          ],
          AppSpacing.h16,
          // The number support asks for first. Shown whole, because half a uuid
          // is not something anyone can search.
          SelectableText(
            'رقم الرحلة: ${trip.id}',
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

  /// «توصيل طلب مطبخ» for a kitchen run, the service's own name otherwise.
  /// A trip whose request carries no service name says «مشوار» rather than an
  /// empty title.
  String get _kind {
    if (trip.isKitchenDelivery) return 'توصيل طلب مطبخ';
    final String name = (trip.serviceName ?? '').trim();
    return name.isEmpty ? 'مشوار' : name;
  }

  @override
  Widget build(BuildContext context) {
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
                  _kind,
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
            at == null ? 'وقتها مش مسجّل' : Dates.dayTime(at),
            key: const ValueKey<String>('trip-details-when'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Both ends of the trip, in words.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String pickup = (trip.pickupAddress ?? '').trim();
    final String drop = (trip.dropAddress ?? '').trim();
    return AppCard(
      key: const ValueKey<String>('trip-details-route'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('المسار', style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          EndpointText(
            key: const ValueKey<String>('trip-details-pickup'),
            color: AppColors.accent,
            text: pickup.isEmpty ? 'عنوان التحميل مش مسجّل على الطلب' : pickup,
            style: theme.textTheme.bodyMedium,
          ),
          for (int i = 0; i < trip.stops.length; i++) ...<Widget>[
            const Divider(height: 18),
            EndpointText(
              color: AppColors.info,
              text: trip.stops[i],
              icon: Icons.pin_drop_rounded,
              style: theme.textTheme.bodySmall,
            ),
          ],
          const Divider(height: 18),
          EndpointText(
            key: const ValueKey<String>('trip-details-drop'),
            color: AppColors.danger,
            text: drop.isEmpty ? 'عنوان النزول مش مسجّل على الطلب' : drop,
            style: theme.textTheme.bodyMedium,
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            icon: Icons.route_rounded,
            label: 'المسافة',
            value: trip.distanceKm > 0
                ? '${trip.distanceKm.fmt(1)} كم'
                : 'مش مسجّلة',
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
    final ThemeData theme = Theme.of(context);
    final int? minutes = _actualMinutes;
    return AppCard(
      key: const ValueKey<String>('trip-details-times'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('الوقت', style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          InfoRow(
            icon: Icons.assignment_turned_in_outlined,
            label: 'استلمت الطلب',
            value: trip.acceptedAt == null ? 'مش مسجّل' : Dates.full(trip.acceptedAt!),
          ),
          InfoRow(
            icon: Icons.play_circle_outline_rounded,
            label: 'بدأت',
            value: trip.startedAt == null ? 'مش مسجّلة' : Dates.full(trip.startedAt!),
          ),
          InfoRow(
            icon: Icons.flag_outlined,
            label: 'خلصت',
            value: trip.completedAt == null ? 'مش مسجّلة' : Dates.full(trip.completedAt!),
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            key: const ValueKey<String>('trip-details-duration'),
            icon: Icons.timer_outlined,
            label: 'المدة',
            value: minutes == null ? 'مش مسجّلة' : Dates.eta(minutes),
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

  String get _paymentLabel {
    switch ((trip.paymentMethod ?? '').trim()) {
      case 'cash':
        return 'نقدًا';
      case 'wallet':
        return 'المحفظة';
      case 'card':
        return 'بطاقة';
      case '':
        return 'مش مسجّلة';
      default:
        return trip.paymentMethod!;
    }
  }

  @override
  Widget build(BuildContext context) {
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
      note = 'الرحلة دي ملهاش سعر مسجّل، فمفيش تفصيل فلوس.';
    } else if (net != null) {
      note = netMoved
          ? 'الصافي ده اللي اتضاف لمحفظتك.'
          : 'الصافي ده اللي اتحصّل من العميل، والعمولة اتخصمت من محفظتك.';
    } else if (book != null && book.isEmpty) {
      note = 'مفيش حركة فلوس مسجّلة على الرحلة دي، فالصافي مش معروف.';
    } else if (book != null && !book.read) {
      note = 'مقدرناش نقرا حركة الفلوس دلوقتي.';
    } else if (ledger.hasError) {
      note = 'مقدرناش نقرا حركة الفلوس دلوقتي.';
    } else {
      note = 'بنجيب حركة الفلوس…';
    }

    return AppCard(
      key: const ValueKey<String>('trip-details-money'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('الفلوس', style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          InfoRow(
            key: const ValueKey<String>('trip-details-fare'),
            label: 'الأجرة',
            value: fareKnown ? Money.format(trip.finalPrice) : 'مش مسجّلة',
          ),
          InfoRow(
            key: const ValueKey<String>('trip-details-commission'),
            label: trip.commissionRate > 0
                ? 'عمولة المنصة (${trip.commissionRate.fmt(0)}%)'
                : 'عمولة المنصة',
            value: commission == null ? 'مش مسجّلة' : Money.format(commission),
          ),
          InfoRow(
            key: const ValueKey<String>('trip-details-net'),
            label: 'صافي أرباحك',
            value: net == null ? 'مش مسجّل' : Money.format(net),
            valueColor: net == null ? AppColors.textSecondary : AppColors.primaryDark,
          ),
          const Divider(height: AppSpacing.s20),
          InfoRow(
            key: const ValueKey<String>('trip-details-payment'),
            icon: Icons.payments_outlined,
            label: 'طريقة الدفع',
            value: _paymentLabel,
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
          Text('العميل', style: theme.textTheme.titleSmall),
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
                      name.isEmpty ? 'الاسم مش مسجّل' : name,
                      key: const ValueKey<String>('trip-details-customer-name'),
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (average != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'تقييمه العام ${average.fmt(1)} من ${Numbers.number(5)}',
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

/// What each side said about the other.
///
/// Two different columns, and they are easy to swap: `rider_rating` is the star
/// the **customer** gave (on this captain), `captain_rating` is the star the
/// **captain** gave. `rate_trip` writes them the other way round from how they
/// read, so the labels here are the whole point.
class _RatingsCard extends StatelessWidget {
  const _RatingsCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('trip-details-ratings'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('التقييم', style: theme.textTheme.titleSmall),
          AppSpacing.h12,
          _ratingRow(
            theme,
            key: const ValueKey<String>('trip-details-rating-received'),
            label: 'تقييم العميل لك',
            stars: trip.riderRating,
            missing: 'العميل لسه ما قيّمش',
          ),
          AppSpacing.h12,
          _ratingRow(
            theme,
            key: const ValueKey<String>('trip-details-rating-given'),
            label: 'تقييمك للعميل',
            stars: trip.captainRating,
            missing: 'انت لسه ما قيّمتوش',
          ),
        ],
      ),
    );
  }

  Widget _ratingRow(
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
            '${stars.fmt(0)} من ${Numbers.number(5)}',
            style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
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
