import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../../rider_orders/domain/entities/ride_request.dart';
import '../../domain/commission.dart';

/// Captain-facing request card: service chip, distance/age line, route with an
/// area tag, price, accept and "قدّم تسعرتك" actions.
class CaptainRequestCard extends StatelessWidget {
  const CaptainRequestCard({
    super.key,
    required this.request,
    this.onTap,
    this.onAccept,
    this.onBid,
    this.distanceFromCaptainKm,
  });

  final RideRequest request;
  final VoidCallback? onTap;
  final VoidCallback? onAccept;
  final VoidCallback? onBid;
  final double? distanceFromCaptainKm;

  String get _area => switch (request.serviceTypeId) {
        'intercity' => 'خارجي',
        'freight' => 'شحن',
        'parcel' => 'طرود',
        'market' => 'طازة',
        'scooter' => 'سكوتر',
        'premium' => 'مميز',
        'pickup' => 'بيك اب',
        _ => 'داخلي',
      };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double km = distanceFromCaptainKm ?? request.distanceKm;
    return AppCard(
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
                request.serviceName.isEmpty ? 'توصيله عامة' : request.serviceName,
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
              ),
              const Spacer(),
              StatusBadge(label: _area, color: AppColors.info),
            ],
          ),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Icon(Icons.near_me_rounded, size: 13, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('يبعد: ${km.toStringAsFixed(1)} كم', style: theme.textTheme.labelSmall),
              AppSpacing.w8,
              Icon(Icons.schedule_rounded, size: 13, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                request.isScheduled && request.scheduledAt != null
                    ? Dates.full(request.scheduledAt!)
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
                _routeLine(
                  theme,
                  Icons.place_rounded,
                  request.dropoff?.address ?? 'بدون وجهة محددة',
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
            children: <Widget>[
              Text(
                '${request.offeredPrice.toStringAsFixed(0)} ج.م',
                style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
              ),
              const Spacer(),
              if (onBid != null)
                OutlinedButton(
                  onPressed: onBid,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('قدم تسعرتك', style: TextStyle(fontSize: 11)),
                ),
              if (onBid != null) AppSpacing.w8,
              if (onAccept != null)
                FilledButton(
                  onPressed: onAccept,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(88, 36),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('اقبل'),
                ),
            ],
          ),
        ],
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
              Text('تفاصيل الأرباح', style: theme.textTheme.titleSmall),
              const Spacer(),
              StatusBadge(label: breakdown.levelName, color: AppColors.primary),
            ],
          ),
          AppSpacing.h8,
          InfoRow(label: 'سعر الرحلة', value: Money.format(breakdown.finalPrice)),
          InfoRow(
            label: 'عمولة المنصة (${breakdown.ratePercent.toStringAsFixed(0)}%)',
            value: '- ${Money.format(breakdown.commission)}',
            valueColor: AppColors.danger,
          ),
          if (breakdown.discountPoints > 0)
            InfoRow(
              label: 'خصم مستواك',
              value: '${breakdown.discountPoints.toStringAsFixed(0)} نقطة',
              valueColor: AppColors.accent,
            ),
          Divider(height: 18, color: theme.dividerColor),
          Row(
            children: <Widget>[
              Text('صافي أرباحك', style: theme.textTheme.titleSmall),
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
      TripStatus.arrived => ('ابدأ التوصيلة', Icons.play_arrow_rounded, () => onAdvance(TripStatus.started)),
      TripStatus.started => ('انتهاء الرحله', Icons.check_circle_rounded, onComplete),
      _ => ('وصلت لنقطة الالتقاء', Icons.location_on_rounded, () => onAdvance(TripStatus.arrived)),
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
