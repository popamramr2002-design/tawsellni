import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/order_submission.dart';
import '../../data/vehicle_details.dart';
import '../../data/vehicle_options.dart';
import '../../domain/entities/ride_request.dart';
import '../../domain/entities/service_type.dart';
import '../../domain/pricing_engine.dart';
import '../providers/order_providers.dart';
import 'service_art.dart';

/// What the review sheet returns: either the request it just created, or a
/// request to open the full map screen instead of submitting from here.
class TripReviewResult {
  const TripReviewResult({this.request, this.openFullDetails = false});

  final RideRequest? request;
  final bool openFullDetails;
}

Future<TripReviewResult?> showTripReviewSheet(
  BuildContext context, {
  required OrderDraft draft,
  required ServiceType service,
  required FareEstimate fare,
  double? distanceKm,
  double? durationMin,
}) {
  return showModalBottomSheet<TripReviewResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => _TripReviewSheet(
      draft: draft,
      service: service,
      fare: fare,
      distanceKm: distanceKm,
      durationMin: durationMin,
    ),
  );
}

class _TripReviewSheet extends ConsumerStatefulWidget {
  const _TripReviewSheet({
    required this.draft,
    required this.service,
    required this.fare,
    this.distanceKm,
    this.durationMin,
  });

  final OrderDraft draft;
  final ServiceType service;
  final FareEstimate fare;
  final double? distanceKm;
  final double? durationMin;

  @override
  ConsumerState<_TripReviewSheet> createState() => _TripReviewSheetState();
}

class _TripReviewSheetState extends ConsumerState<_TripReviewSheet> {
  bool _submitting = false;

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final RideRequest request = await const OrderSubmission().submit(
        ref,
        widget.draft,
        distanceKm: widget.distanceKm,
        durationMin: widget.durationMin,
      );
      if (!mounted) return;
      Navigator.of(context).pop(TripReviewResult(request: request));
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final OrderDraft draft = widget.draft;
    final ServiceType service = widget.service;
    final double price = draft.riderPrice ?? widget.fare.suggested;
    final double distanceKm = widget.distanceKm ?? draft.distanceKm;
    final double durationMin = widget.durationMin ?? draft.durationMin;
    final String label = draft.variant ?? service.name;
    final String key = draft.vehicleKey ?? service.code;
    final VehicleDetail detail =
        VehicleDetailsSettings.resolve(key: key, label: label);
    final double hourly =
        VehicleOptionsSettings.hourlyRateFor(key) ?? service.hourlyRate;
    final bool isWallet = draft.paymentMethod == 'wallet';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('المراجعة النهائية', style: theme.textTheme.titleLarge),
            const SizedBox(height: 2),
            Text(
              'هذه هي كل التفاصيل التي اخترتها — راجعها قبل إرسال الطلب.',
              style: theme.textTheme.labelSmall,
            ),
            AppSpacing.h16,
            AppCard(
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      ServiceArt(
                        kind: draft.variant == null
                            ? ServiceArt.kindForService(service.code)
                            : ServiceArt.kindForLabel(draft.variant!),
                        size: 58,
                        radius: 16,
                        selected: true,
                        settingsKey: key,
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(label, style: theme.textTheme.titleSmall),
                            Text(
                              detail.hasWeight
                                  ? '${service.name} • ${detail.weightLabel}'
                                  : service.name,
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${price.toStringAsFixed(0)} ج.م',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                  Divider(height: 22, color: theme.dividerColor),
                  InfoRow(
                    label: 'من',
                    value: draft.pickup.address,
                    icon: Icons.radio_button_checked_rounded,
                  ),
                  if (draft.dropoff != null)
                    InfoRow(
                      label: 'إلى',
                      value: draft.dropoff!.address,
                      icon: Icons.place_rounded,
                    ),
                  for (int i = 0; i < draft.stops.length; i++)
                    InfoRow(
                      label: 'محطة ${i + 3}',
                      value: draft.stops[i].address,
                      icon: Icons.adjust_rounded,
                    ),
                ],
              ),
            ),
            AppSpacing.h12,
            AppCard(
              child: Column(
                children: <Widget>[
                  InfoRow(
                    label: 'المسافة',
                    value: '${distanceKm.toStringAsFixed(1)} كم',
                    icon: Icons.route_rounded,
                  ),
                  InfoRow(
                    label: 'الزمن المتوقع',
                    value: '${durationMin.toStringAsFixed(0)} دقيقة',
                    icon: Icons.timer_outlined,
                  ),
                  InfoRow(
                    label: 'موعد الرحلة',
                    value: draft.scheduledAt == null
                        ? 'الآن'
                        : Dates.full(draft.scheduledAt!),
                    icon: Icons.calendar_month_rounded,
                  ),
                  InfoRow(
                    label: 'طريقة الدفع',
                    value: isWallet ? 'المحفظة' : 'كاش',
                    icon: Icons.account_balance_wallet_rounded,
                  ),
                  if (widget.fare.isHourly)
                    InfoRow(
                      label: 'تسعير الساعة',
                      value: '${widget.fare.hourlyRate.toStringAsFixed(0)} ج.م × '
                          '${widget.fare.billableHours.toStringAsFixed(0)} ساعة',
                      icon: Icons.schedule_rounded,
                    )
                  else if (hourly > 0)
                    InfoRow(
                      label: 'سعر الساعة (لأكثر من وجهة)',
                      value: '${hourly.toStringAsFixed(0)} ج.م',
                      icon: Icons.schedule_rounded,
                    ),
                  if (draft.notes.trim().isNotEmpty)
                    InfoRow(
                      label: draft.requiresShipmentDetails ? 'تفاصيل الشحنة' : 'ملاحظات',
                      value: draft.notes.trim(),
                      icon: Icons.sticky_note_2_outlined,
                    ),
                ],
              ),
            ),
            AppSpacing.h16,
            AppButton(
              label: draft.scheduledAt == null ? 'تأكيد وإرسال الطلب' : 'جدولة الطلب',
              icon: Icons.send_rounded,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
            AppSpacing.h8,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(
                          const TripReviewResult(openFullDetails: true),
                        ),
                icon: const Icon(Icons.map_rounded, size: 18),
                label: const Text('مراجعة الخريطة والتفاصيل الكاملة'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
