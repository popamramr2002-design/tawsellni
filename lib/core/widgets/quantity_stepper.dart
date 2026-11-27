import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';
import '../utils/arabic_digits.dart';

/// −/+ stepper used by grocery, school seats and add-ons.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 99,
    this.unit,
    this.compact = false,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final String? unit;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final double side = compact ? 30 : 36;
    return Semantics(
      label: unit == null ? 'الكمية ${ArabicDigits.format(value)}' : 'الكمية ${ArabicDigits.format(value)} $unit',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _StepButton(
            icon: Icons.remove_rounded,
            enabled: value > min,
            onTap: () => onChanged(value - 1),
            side: side,
            buttonKey: const ValueKey<String>('quantity-minus'),
            label: 'تقليل الكمية',
          ),
          Container(
            constraints: BoxConstraints(minWidth: side + 10),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              unit == null
                  ? ArabicDigits.format(value)
                  : '${ArabicDigits.format(value)} $unit',
              style: AppTextStyles.h4(AppColors.textPrimary),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            enabled: value < max,
            onTap: () => onChanged(value + 1),
            side: side,
            buttonKey: const ValueKey<String>('quantity-plus'),
            label: 'زيادة الكمية',
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
    required this.side,
    required this.buttonKey,
    required this.label,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  final double side;
  final Key buttonKey;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        key: buttonKey,
        borderRadius: AppRadius.smAll,
        onTap: enabled ? onTap : null,
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(
            color: enabled ? AppColors.primarySoft : AppColors.surfaceMuted,
            borderRadius: AppRadius.smAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Icon(
            icon,
            size: side * 0.52,
            color: enabled ? AppColors.primary : AppColors.textTertiary,
          ),
        ),
      ),
    );
  }
}
