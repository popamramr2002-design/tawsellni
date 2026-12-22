import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/pricing_engine.dart';

/// What the rider is paying for, line by line, instead of one unexplained number.
///
/// Every line here is a value the pricing engine actually produced
/// ([FareEstimate]): distance, duration, the hourly rate when the service bills
/// by the hour, the computed fare, and the minimum-fare floor when it lifted the
/// number. Nothing is invented to make the card look fuller.
///
/// This is the live replacement for `booking_summary_card.dart`, which only ever
/// rendered inside the dead `rider_home_screen.dart`. Stage 3 owns this widget,
/// so the cleanup stage can delete that file without losing anything the confirm
/// screen needs.
class FareBreakdownCard extends StatelessWidget {
  const FareBreakdownCard({
    super.key,
    required this.fare,
    required this.price,
    this.priceLabel,
  });

  final FareEstimate fare;

  /// What will actually be charged: the rider's price when negotiation is on,
  /// otherwise the suggestion.
  final double price;

  /// Optional caption under the total (e.g. «سعرك» vs «السعر المقترح»).
  final String? priceLabel;

  static const String cardKey = 'fare-breakdown';
  static const String totalKey = 'fare-total';

  @override
  Widget build(BuildContext context) {
    final bool liftedByMinimum = fare.suggested > fare.raw + 0.01;
    final bool hourly = fare.isHourly;

    return AppCard(
      key: const ValueKey<String>(cardKey),
      semanticLabel: context.l10n.t('fareBreakdownTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('fareBreakdownTitle'),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
          AppSpacing.h12,
          _line(
            context,
            Icons.route_rounded,
            context.l10n.t('fareDistance'),
            '${fare.distanceKm.toStringAsFixed(1)} ${context.l10n.t('km')}',
          ),
          AppSpacing.h8,
          _line(
            context,
            Icons.timer_outlined,
            context.l10n.t('fareDuration'),
            '${fare.durationMin.toStringAsFixed(0)} ${context.l10n.t('minutes')}',
          ),
          if (hourly) ...<Widget>[
            AppSpacing.h8,
            _line(
              context,
              Icons.schedule_rounded,
              context.l10n.t('farePerHour'),
              '${fare.hourlyRate.toStringAsFixed(0)} × ${fare.billableHours.toStringAsFixed(0)}',
            ),
          ],
          AppSpacing.h8,
          _line(
            context,
            Icons.calculate_outlined,
            context.l10n.t('fareComputed'),
            Money.format(fare.raw),
          ),
          if (liftedByMinimum) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.info_outline_rounded, size: 14, color: AppColors.warning),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    context.l10n.t('fareMinFareNote', <String, Object?>{
                      'min': fare.minFare.toStringAsFixed(0),
                    }),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h12,
          Divider(height: 1, color: AppColors.border),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      context.l10n.t('fareTotal'),
                      style: AppTextStyles.body13(AppColors.textSecondary),
                    ),
                    if (priceLabel != null)
                      Text(
                        priceLabel!,
                        style: AppTextStyles.micro9(AppColors.textTertiary),
                      ),
                  ],
                ),
              ),
              Text(
                Money.format(price),
                key: const ValueKey<String>(totalKey),
                style: AppTextStyles.h3(AppColors.primaryDeep),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, IconData icon, String label, String value) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 16, color: AppColors.primary),
        AppSpacing.w8,
        Expanded(
          child: Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
        ),
        Text(value, style: AppTextStyles.body13(AppColors.textPrimary)),
      ],
    );
  }
}
