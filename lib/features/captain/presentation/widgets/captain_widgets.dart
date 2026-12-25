import '../../../../core/l10n/locale_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/request_kind.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/commission.dart';
import '../../../../core/format/numbers.dart';

/// Captain-facing request card: service chip, distance/age line, route with an
/// area tag, price, accept and "قدّم تسعرتك" actions.
class CaptainRequestCard extends StatelessWidget {
  const CaptainRequestCard({
    super.key,
    required this.request,
    this.onTap,
    this.onAccept,
    this.onBid,
    this.onHide,
    this.onComplaint,
    this.onShowDetails,
    this.distanceFromCaptainKm,
  });

  final RideRequest request;
  final VoidCallback? onTap;
  final VoidCallback? onAccept;
  final VoidCallback? onBid;

  /// Swipe left. Hides the request from this captain only; the rider and every
  /// other captain still see it.
  final VoidCallback? onHide;

  /// «شكوى» in the right-swipe actions. Goes to the admin attached to the
  /// request, and never takes the request off the board.
  final VoidCallback? onComplaint;

  /// «عرض» in the right-swipe actions, and what tapping the card does.
  final VoidCallback? onShowDetails;
  final double? distanceFromCaptainKm;

  /// The service's name as a key. The card is read by a captain, so the words
  /// live in the ARB with the rest of the copy; a getter here could only hold a
  /// second copy of them.
  String get _areaKey => switch (request.serviceTypeId) {
        'intercity' => 'captainAreaIntercity',
        'freight' => 'captainAreaFreight',
        'parcel' => 'captainAreaParcel',
        'market' => 'captainAreaMarket',
        'scooter' => 'captainAreaScooter',
        'premium' => 'captainAreaPremium',
        'pickup' => 'captainAreaPickup',
        _ => 'captainAreaLocal',
      };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Two distances, two meanings: how far he must ride to reach the pickup, and
    // how long the paid trip is. Never the same number, never the same wording.
    final double? fromCaptainKm = distanceFromCaptainKm;
    final double tripKm = request.distanceKm;
    // The type decides what the card says. A kitchen order with a rider's fare
    // and «بدون وجهة» on it is the card he photographed.
    final RequestKind kind = request.kind;
    final Widget card = AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.check_circle_rounded, size: 15, color: AppColors.primary),
              AppSpacing.w8,
              Text(
                request.serviceName.isEmpty
                    ? context.l10n.t('captainGeneralDelivery')
                    : request.serviceName,
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
              ),
              const Spacer(),
              StatusBadge(
                label: kind.isKitchen
                    ? context.l10n.t('captainAreaKitchen')
                    : context.l10n.t(_areaKey),
                color: kind.isKitchen ? AppColors.accent : AppColors.info,
              ),
            ],
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Icon(Icons.near_me_rounded, size: 13, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                fromCaptainKm == null
                    ? context.l10n.t('requestDistanceUnknown')
                    : context.l10n.t('requestFromCaptain', <String, Object?>{'km': fromCaptainKm.fmt(1)}),
                key: const ValueKey<String>('request-from-captain'),
                style: theme.textTheme.labelSmall,
              ),
              AppSpacing.w8,
              Icon(Icons.schedule_rounded, size: 13, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                // A date next to a distance reads like part of the distance, so
                // a scheduled one says what it is.
                request.isScheduled && request.scheduledAt != null
                    ? context.l10n.t('requestScheduledAt', <String, Object?>{'at': Dates.full(request.scheduledAt!)})
                    : Dates.relative(request.createdAt),
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
          AppSpacing.h8,
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppRadius.smAll,
            ),
            child: Column(
              children: <Widget>[
                _routeLine(theme, Icons.add_location_alt_rounded, request.pickup.address, AppColors.accent),
                const SizedBox(height: 6),
                // A destination with no point behind it is said out loud: the
                // map will not route him, and the card must not draw a stop that
                // does not exist.
                _routeLine(
                  theme,
                  Icons.place_rounded,
                  request.hasDropoffPin
                      ? request.dropoff!.address
                      : (request.dropoff?.address.trim().isNotEmpty ?? false)
                          ? context.l10n.t('captainAddressNoPin',
                              <String, Object?>{'address': request.dropoff!.address})
                          : context.l10n.t('captainAddressMissing'),
                  AppColors.danger,
                ),
                if (request.notes != null && request.notes!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Icon(Icons.sticky_note_2_outlined, size: 12, color: AppColors.textSecondary),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          request.notes!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.h8,
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              // The price block takes what is left after the two buttons, so a
              // long line wraps instead of pushing them off the card.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '${request.offeredPrice.fmt(0)} ${context.l10n.t('requestPrice')}',
                      key: const ValueKey<String>('request-price'),
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(color: AppColors.primaryDark),
                    ),
                    Text(
                      // A kitchen order is not priced by the kilometre: he is
                      // paid the delivery fee and collects the customer's cash.
                      kind.isKitchen
                          ? <String>[
                              // What he takes at the door, said as such — and
                              // «مدفوع بالكامل» rather than a zero.
                              if (request.dueAmount != null)
                                request.paidInFull
                                    ? context.l10n.t('receiptStatusPaid')
                                    // Whole or not at all: a sentence whose
                                    // amount is missing is a line with a hole in
                                    // it, and a hole reads as a typo.
                                    : (context.l10n.tOrNull(
                                          'captainCollectFromCustomer',
                                          <String, Object?>{
                                            'amount': request.dueAmount!.fmt(0),
                                          },
                                        ) ??
                                        '')
                              else
                                kind.priceLabel(context.l10n),
                              if ((request.itemsSummary ?? '').trim().isNotEmpty)
                                request.itemsSummary!,
                            ].join(' · ')
                          : <String>[
                              if (tripKm > 0)
                                context.l10n.t('requestTripDistance',
                                    <String, Object?>{'km': tripKm.fmt(1)})
                              else
                                context.l10n.t('requestTripDistanceUnknown'),
                              if (tripKm > 0)
                                context.l10n.t('requestPerKm', <String, Object?>{
                                  'price': (request.offeredPrice / tripKm).fmt(1),
                                }),
                            ].join(' · '),
                      key: const ValueKey<String>('request-trip-km'),
                      style: theme.textTheme.labelSmall,
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
              AppSpacing.w8,
              if (onBid != null)
                OutlinedButton(
                  onPressed: onBid,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    context.l10n.t('captainPlaceBid'),
                    style: AppTextStyles.caption11(AppColors.textPrimary),
                  ),
                ),
              if (onBid != null) AppSpacing.w8,
              // Both actions visible: the button is the fast path, the gesture
              // is the shortcut, and neither replaces the other.
              if (onHide != null)
                OutlinedButton(
                  key: ValueKey<String>('request-reject-${request.id}'),
                  onPressed: onHide,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(56, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.danger,
                  ),
                  child: Text(context.l10n.t('requestReject')),
                ),
              if (onHide != null && onAccept != null) AppSpacing.w8,
              if (onAccept != null)
                FilledButton(
                  onPressed: onAccept,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(72, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(context.l10n.t('requestAccept')),
                ),
            ],
          ),
        ],
      ),
    );

    return GestureDetector(
      key: ValueKey<String>('request-gestures-${request.id}'),
      // Horizontal drags only, so a vertical scroll through the board still
      // scrolls instead of dismissing the card the finger passed over.
      onHorizontalDragEnd: (DragEndDetails details) {
        final double velocity = details.primaryVelocity ?? 0;
        if (velocity <= -250 && onHide != null) {
          onHide!();
          return;
        }
        if (velocity >= 250) _showActions(context);
      },
      child: card,
    );
  }

  /// Right swipe: the three actions the captain can take without accepting.
  void _showActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              key: const ValueKey<String>('request-action-hide'),
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text(context.l10n.t('requestHide')),
              subtitle: Text(context.l10n.t('requestHideSubtitle')),
              onTap: () {
                Navigator.of(sheet).pop();
                onHide?.call();
              },
            ),
            ListTile(
              key: const ValueKey<String>('request-action-complaint'),
              leading: const Icon(Icons.report_problem_outlined),
              title: Text(context.l10n.t('requestComplaint')),
              subtitle: Text(context.l10n.t('requestComplaintSubtitle')),
              onTap: () {
                Navigator.of(sheet).pop();
                onComplaint?.call();
              },
            ),
            ListTile(
              key: const ValueKey<String>('request-action-show'),
              leading: const Icon(Icons.open_in_new_rounded),
              title: Text(context.l10n.t('requestShow')),
              subtitle: Text(context.l10n.t('requestShowSubtitle')),
              onTap: () {
                Navigator.of(sheet).pop();
                onShowDetails?.call();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _routeLine(ThemeData theme, IconData icon, String text, Color color) => Row(
        children: <Widget>[
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      );
}

/// Commission breakdown card shown to the captain before/after completion.
class CommissionCard extends StatelessWidget {
  const CommissionCard({super.key, required this.breakdown});

  final CommissionBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(context.l10n.t('captainEarningsDetail'),
                  style: theme.textTheme.titleSmall),
              const Spacer(),
              StatusBadge(label: breakdown.levelName, color: AppColors.primary),
            ],
          ),
          AppSpacing.h8,
          InfoRow(
            label: context.l10n.t('captainTripFare'),
            value: Money.format(breakdown.finalPrice),
          ),
          // The rate is part of the label. Without it the label is a bracket
          // with nothing in it, so the row is dropped instead of printed.
          if (context.l10n.tOrNull('captainPlatformCommission',
                  <String, Object?>{'percent': breakdown.ratePercent.fmt(0)}) !=
              null)
            InfoRow(
              label: context.l10n.t('captainPlatformCommission',
                  <String, Object?>{'percent': breakdown.ratePercent.fmt(0)}),
              value: '- ${Money.format(breakdown.commission)}',
              valueColor: AppColors.danger,
            ),
          if (breakdown.discountPoints > 0)
            InfoRow(
              label: context.l10n.t('captainTierDiscount'),
              value: context.l10n.t('captainPoints',
                  <String, Object?>{'points': breakdown.discountPoints.fmt(0)}),
              valueColor: AppColors.accent,
            ),
          Divider(height: 18, color: theme.dividerColor),
          Row(
            children: <Widget>[
              Text(context.l10n.t('captainNetEarnings'),
                  style: theme.textTheme.titleSmall),
              const Spacer(),
              Text(
                Money.format(breakdown.netEarning),
                style: theme.textTheme.titleMedium?.copyWith(color: AppColors.accent),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Trip action button row used by the active trip screen.
class TripActionBar extends StatelessWidget {
  const TripActionBar({
    super.key,
    required this.trip,
    required this.onAdvance,
    required this.onComplete,
    this.busy = false,
  });

  final Trip trip;
  final void Function(TripStatus status) onAdvance;
  final VoidCallback onComplete;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    if (trip.isFinished) {
      return const SizedBox.shrink();
    }
    final (String label, IconData icon, VoidCallback action) next = switch (trip.status) {
      TripStatus.arrived => (
          context.l10n.t('captainTripStart'),
          Icons.play_arrow_rounded,
          () => onAdvance(TripStatus.started)
        ),
      TripStatus.started => (
          context.l10n.t('captainTripEnd'),
          Icons.check_circle_rounded,
          onComplete
        ),
      _ => (
          context.l10n.t('captainTripArrived'),
          Icons.location_on_rounded,
          () => onAdvance(TripStatus.arrived)
        ),
    };
    return AppButton(
      label: next.$1,
      icon: next.$2,
      loading: busy,
      onPressed: busy ? null : next.$3,
      tone: trip.status == TripStatus.started ? AppButtonTone.success : AppButtonTone.primary,
    );
  }
}
