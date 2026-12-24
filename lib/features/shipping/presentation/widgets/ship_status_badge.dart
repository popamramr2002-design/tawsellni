import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/entities/shipment_models.dart';

/// Pill that names the current shipping step.
///
/// Colours are fixed semantics (amber = waiting, blue = moving, green = done,
/// red = cancelled) so a shipment reads the same on every install.
class ShipStatusBadge extends StatelessWidget {
  const ShipStatusBadge(this.status, {super.key, this.compact = false});

  final ShipmentStatus status;
  final bool compact;

  static const String widgetKey = 'ship-status-badge';

  (Color background, Color foreground, IconData icon) get _style => switch (status) {
        ShipmentStatus.pending => (AppColors.warning.withValues(alpha: 0.14), AppColors.warning, Icons.hourglass_top_rounded),
        ShipmentStatus.assigned => (AppColors.primary.withValues(alpha: 0.14), AppColors.primary, Icons.delivery_dining_rounded),
        ShipmentStatus.pickedUp => (AppColors.info.withValues(alpha: 0.12), AppColors.info, Icons.inventory_2_rounded),
        ShipmentStatus.inTransit => (AppColors.primary.withValues(alpha: 0.14), AppColors.primary, Icons.local_shipping_rounded),
        ShipmentStatus.atHub => (AppColors.purple.withValues(alpha: 0.12), AppColors.purple, Icons.warehouse_rounded),
        ShipmentStatus.outForDelivery => (AppColors.secondarySoft, AppColors.secondaryDark, Icons.delivery_dining_rounded),
        ShipmentStatus.returning => (AppColors.warningBg, AppColors.warning, Icons.undo_rounded),
        ShipmentStatus.delivered => (AppColors.success.withValues(alpha: 0.14), AppColors.success, Icons.check_circle_rounded),
        ShipmentStatus.cancelled => (AppColors.danger.withValues(alpha: 0.12), AppColors.danger, Icons.cancel_rounded),
      };

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground, IconData icon) = _style;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'حالة الشحنة: ${status.label}',
      child: Container(
        key: const ValueKey<String>(widgetKey),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpacing.s8 : AppSpacing.s12,
          vertical: compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: foreground.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: compact ? 12 : 14, color: foreground),
            const SizedBox(width: 4),
            Text(
              status.label,
              style: (compact ? AppTextStyles.micro9(foreground) : AppTextStyles.caption11(foreground))
                  .copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
