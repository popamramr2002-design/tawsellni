import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../domain/entities/kitchen_models.dart';
import 'widgets/kitchen_widgets.dart';

/// The units of one dish, asked for only when there is a real choice.
///
/// A dish sold by the kilo, the half and the quarter cannot be added by a single
/// tap without guessing which one the customer meant. This sheet lists them with
/// their prices and returns the one she picked, so the control in the list stays
/// a one-tap add for an ordinary dish and never adds something nobody chose.
///
/// Returns the unit chosen, or null when the sheet was dismissed.
Future<KitchenDish?> showDishUnitSheet(
  BuildContext context, {
  required Kitchen kitchen,
  required KitchenDish dish,
  required List<KitchenDish> units,
}) {
  return showModalBottomSheet<KitchenDish>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.s20)),
    ),
    builder: (BuildContext inner) => _DishUnitSheet(
      kitchen: kitchen,
      dish: dish,
      units: units,
    ),
  );
}

class _DishUnitSheet extends StatelessWidget {
  const _DishUnitSheet({
    required this.kitchen,
    required this.dish,
    required this.units,
  });

  final Kitchen kitchen;
  final KitchenDish dish;
  final List<KitchenDish> units;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      key: const ValueKey<String>('dish-unit-sheet'),
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s16,
          AppSpacing.s12,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              kitchen.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h2,
            Text(
              dish.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.h3(AppColors.textPrimary),
            ),
            AppSpacing.h4,
            Text(
              context.l10n.t('kitchenUnitsTitle'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h12,
            // One row per unit. Tapping the row is the whole interaction: the
            // price is on the row, so there is nothing left to confirm.
            for (final KitchenDish unit in units) ...<Widget>[
              _UnitChoice(
                unit: unit,
                onTap: unit.available ? () => Navigator.of(context).pop(unit) : null,
              ),
              AppSpacing.h8,
            ],
          ],
        ),
      ),
    );
  }
}

class _UnitChoice extends StatelessWidget {
  const _UnitChoice({required this.unit, this.onTap});

  final KitchenDish unit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: AppRadius.mdAll,
      child: InkWell(
        key: ValueKey<String>('dish-unit-choice-${unit.id}'),
        onTap: onTap,
        borderRadius: AppRadius.mdAll,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: AppSpacing.s12,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  unit.unit.trim().isEmpty ? unit.name : unit.unit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
              ),
              AppSpacing.w8,
              Text(
                unit.available
                    ? kitchenMoney(unit.price)
                    : context.l10n.t('kitchenUnavailable'),
                style: AppTextStyles.body13Strong(
                  unit.available ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
              AppSpacing.w8,
              Icon(
                Icons.add_circle_rounded,
                size: 22,
                color: unit.available ? AppColors.primary : AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
