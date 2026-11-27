import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../data/vehicle_details.dart';
import '../../data/vehicle_options.dart';
import '../../domain/entities/service_category.dart';
import 'service_art.dart';

/// Opens the «تفاصيل المركبة» card for a vehicle the rider just tapped.
///
/// The description, the load range, the seats and the handling note all come
/// from [VehicleDetailsSettings], which the dashboard writes, so the rider sees
/// exactly what the vehicle can carry before confirming the trip.
Future<void> showVehicleDetailsSheet(
  BuildContext context, {
  required ServiceMenuItem item,
  required bool isSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => _VehicleDetailsSheet(
      item: item,
      isSelected: isSelected,
    ),
  );
}

class _VehicleDetailsSheet extends StatelessWidget {
  const _VehicleDetailsSheet({required this.item, required this.isSelected});

  final ServiceMenuItem item;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final VehicleDetail detail = VehicleDetailsSettings.resolve(
      key: item.key,
      label: item.label,
    );
    final double hourly =
        VehicleOptionsSettings.hourlyRateFor(item.key) ?? item.service.hourlyRate;
    final bool carriesWeight = detail.hasWeight || detail.minWeightKg > 0;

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
            Row(
              children: <Widget>[
                ServiceArt(
                  kind: ServiceArt.kindForItem(item),
                  size: 76,
                  radius: 20,
                  selected: true,
                  settingsKey: item.key,
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(item.label, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        item.service.name,
                        style: theme.textTheme.labelSmall,
                      ),
                      if (isSelected) ...<Widget>[
                        AppSpacing.h8,
                        StatusBadge(
                          label: 'المركبة المختارة',
                          color: AppColors.accent,
                          icon: Icons.check_circle_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (detail.description.isNotEmpty) ...<Widget>[
              AppSpacing.h16,
              Text(detail.description, style: theme.textTheme.bodyMedium),
            ],
            AppSpacing.h16,
            if (carriesWeight)
              _DetailRow(
                icon: Icons.scale_rounded,
                label: 'سعة الحمولة',
                value: detail.weightLabel.isEmpty
                    ? 'حتى ${detail.maxWeightKg.toStringAsFixed(0)} كجم'
                    : detail.weightLabel,
              ),
            if (detail.seats > 0)
              _DetailRow(
                icon: Icons.event_seat_rounded,
                label: 'عدد الركاب',
                value: '${detail.seats} أشخاص',
              ),
            _DetailRow(
              icon: Icons.payments_rounded,
              label: 'يبدأ من',
              value: '${item.service.minFare.toStringAsFixed(0)} ج.م',
            ),
            if (hourly > 0)
              _DetailRow(
                icon: Icons.schedule_rounded,
                label: 'الأجرة بالساعة',
                value: '${hourly.toStringAsFixed(0)} ج.م / ساعة',
              ),
            if (detail.note.isNotEmpty) ...<Widget>[
              AppSpacing.h12,
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: AppRadius.mdAll,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.info_outline_rounded, size: 18, color: AppColors.warning),
                    AppSpacing.w8,
                    Expanded(
                      child: Text(detail.note, style: theme.textTheme.labelMedium),
                    ),
                  ],
                ),
              ),
            ],
            AppSpacing.h16,
            AppButton(
              label: isSelected ? 'متابعة بالمركبة المختارة' : 'اختيار هذه المركبة',
              icon: Icons.check_rounded,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.smAll,
            ),
            child: Icon(icon, size: 17, color: AppColors.primaryDark),
          ),
          AppSpacing.w12,
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}
