import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/service_type.dart';
import '../../data/negotiation_settings.dart';
import '../../domain/pricing_engine.dart';
import '../providers/order_providers.dart';
import 'order_widgets.dart';

/// Everything the rider used to open «تأكيد الطلب» for, on one card at the
/// bottom of the home screen: distance, duration, the suggested fare, the
/// editable price, the trip time, the payment method and the notes — plus the
/// «تأكيد الرحلة» button that opens the final review.
class BookingSummaryCard extends ConsumerStatefulWidget {
  const BookingSummaryCard({
    super.key,
    required this.draft,
    required this.service,
    required this.fare,
    required this.price,
    required this.onPriceChanged,
    required this.onPickSchedule,
    required this.onClearSchedule,
    required this.onConfirm,
  });

  final OrderDraft draft;
  final ServiceType service;
  final FareEstimate fare;
  final double price;
  final ValueChanged<double> onPriceChanged;
  final VoidCallback onPickSchedule;
  final VoidCallback onClearSchedule;
  final VoidCallback onConfirm;

  @override
  ConsumerState<BookingSummaryCard> createState() => _BookingSummaryCardState();
}

class _BookingSummaryCardState extends ConsumerState<BookingSummaryCard> {
  late final TextEditingController _notes =
      TextEditingController(text: widget.draft.notes);

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final OrderDraft draft = widget.draft;
    final ServiceType service = widget.service;
    final FareEstimate fare = widget.fare;
    final double walletBalance =
        ref.watch(walletSummaryProvider).valueOrNull?.balance ?? 0;
    final bool wallet = draft.paymentMethod == 'wallet';
    final bool requiresDetails = draft.requiresShipmentDetails;
    final String? shipmentError = draft.shipmentDetailsError;
    final List<double> quickPicks =
        ref.read(pricingEngineProvider).quickPicks(fare.suggested);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.receipt_long_rounded, size: 19, color: AppColors.primary),
              AppSpacing.w8,
              Text('ملخص الرحلة', style: theme.textTheme.titleSmall),
              const Spacer(),
              if (draft.isReady)
                StatusBadge(
                  label: '${draft.stops.length + 2} وجهات',
                  color: draft.isMultiDestination ? AppColors.accent : AppColors.info,
                  icon: Icons.route_rounded,
                ),
            ],
          ),
          AppSpacing.h12,
          Row(
            children: <Widget>[
              _Stat(
                icon: Icons.route_rounded,
                label: 'المسافة',
                value: '${draft.distanceKm.toStringAsFixed(1)} كم',
              ),
              _Stat(
                icon: Icons.timer_outlined,
                label: 'الزمن',
                value: '${draft.durationMin.toStringAsFixed(0)} د',
              ),
              _Stat(
                icon: Icons.speed_rounded,
                label: 'الحد الأدنى',
                value: '${service.minFare.toStringAsFixed(0)} ج.م',
              ),
            ],
          ),
          if (fare.isHourly) ...<Widget>[
            AppSpacing.h8,
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.mdAll,
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.schedule_rounded, size: 17, color: AppColors.primaryDark),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'أكثر من وجهة — الأجرة بالساعة: '
                      '${fare.hourlyRate.toStringAsFixed(0)} ج.م × '
                      '${fare.billableHours.toStringAsFixed(0)} ساعة',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Divider(height: 24, color: theme.dividerColor),
          // Negotiation off → no price field, just the fare (migration 0072).
          if (NegotiationSettings.enabled)
            PriceEditor(
              suggested: fare.suggested,
              value: widget.price,
              minFare: service.minFare,
              minPrice: NegotiationSettings.minPriceFor(fare.suggested),
              maxPrice: NegotiationSettings.maxPriceFor(fare.suggested),
              quickPicks: quickPicks,
              onChanged: widget.onPriceChanged,
            )
          else
            Row(
              children: <Widget>[
                Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.primary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    context.l10n.t('negotiationOffNote'),
                    style: theme.textTheme.labelSmall,
                  ),
                ),
                Text(
                  Money.format(fare.suggested),
                  style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
                ),
              ],
            ),
          if (NegotiationSettings.enabled && widget.price < service.minFare) ...<Widget>[
            AppSpacing.h8,
            Text(
              'السعر أقل من الحد الأدنى لهذه الخدمة '
              '(${service.minFare.toStringAsFixed(0)} ج.م)',
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ],
          Divider(height: 24, color: theme.dividerColor),
          Text('موعد الرحلة', style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: ChoiceChip(
                  label: const Text('الآن'),
                  selected: draft.scheduledAt == null,
                  onSelected: (_) => widget.onClearSchedule(),
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: draft.scheduledAt == null ? Colors.white : null,
                  ),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: ChoiceChip(
                  label: Text(
                    draft.scheduledAt == null ? 'لاحقًا' : Dates.dayTime(draft.scheduledAt!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: draft.scheduledAt != null,
                  onSelected: (_) => widget.onPickSchedule(),
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: draft.scheduledAt != null ? Colors.white : null,
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 24, color: theme.dividerColor),
          Text('طريقة الدفع', style: theme.textTheme.titleSmall),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: ChoiceChip(
                  label: const Text('كاش'),
                  selected: !wallet,
                  onSelected: (_) =>
                      ref.read(orderDraftProvider.notifier).setPaymentMethod('cash'),
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: !wallet ? Colors.white : null,
                  ),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: ChoiceChip(
                  label: const Text('المحفظة'),
                  selected: wallet,
                  onSelected: (_) =>
                      ref.read(orderDraftProvider.notifier).setPaymentMethod('wallet'),
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: wallet ? Colors.white : null,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Text(
            wallet
                ? walletBalance >= widget.price
                    ? 'يُخصم المبلغ من رصيد محفظتك (${walletBalance.toStringAsFixed(2)} ج.م).'
                    : 'رصيد محفظتك ${walletBalance.toStringAsFixed(2)} ج.م لا يكفي — اشحن المحفظة أو ادفع كاش.'
                : 'ادفع نقدًا للكابتن، والعمولة تُخصم من محفظته تلقائيًا.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: wallet && walletBalance < widget.price ? AppColors.danger : null,
            ),
          ),
          Divider(height: 24, color: theme.dividerColor),
          TextField(
            controller: _notes,
            maxLines: 3,
            minLines: 2,
            decoration: InputDecoration(
              labelText: requiresDetails ? 'تفاصيل الشحنة (مطلوب)' : 'تفاصيل للكابتن (اختياري)',
              hintText: requiresDetails
                  ? 'مثال: غسالة 60 كجم — تحتاج فردين للتحميل'
                  : 'مثال: معايا شنطة كبيرة',
              prefixIcon: const Icon(Icons.sticky_note_2_outlined),
            ),
            onChanged: (String value) =>
                ref.read(orderDraftProvider.notifier).setNotes(value),
          ),
          if (requiresDetails) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(
                  shipmentError == null
                      ? Icons.check_circle_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 15,
                  color: shipmentError == null ? AppColors.accent : AppColors.warning,
                ),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    shipmentError ?? 'تظهر هذه التفاصيل للكابتن قبل قبول الطلب.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: shipmentError == null ? AppColors.accent : AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
          ],
          AppSpacing.h16,
          AppButton(
            label: draft.scheduledAt == null ? 'تأكيد الرحلة' : 'تأكيد الرحلة المجدولة',
            icon: Icons.check_circle_outline_rounded,
            onPressed: widget.onConfirm,
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: <Widget>[
          Icon(icon, size: 17, color: AppColors.primary),
          const SizedBox(height: 3),
          Text(value, style: theme.textTheme.titleSmall),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}
