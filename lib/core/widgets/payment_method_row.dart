import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// One selectable payment method: brand tile + name + masked detail + radio.
///
/// The widget is deliberately provider-agnostic; Step 12 feeds it the active
/// methods from `app_settings.payments`.
class PaymentMethodRow extends StatelessWidget {
  const PaymentMethodRow({
    super.key,
    required this.label,
    required this.icon,
    this.detail,
    this.brandColor,
    this.selected = false,
    this.enabled = true,
    this.onTap,
    this.trailingLabel,
  });

  final String label;
  final IconData icon;
  final String? detail;
  final Color? brandColor;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final Color tint = brandColor ?? AppColors.primary;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: enabled,
      label: detail == null ? label : '$label، $detail',
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: InkWell(
          key: ValueKey<String>('payment-method-$label'),
          borderRadius: AppRadius.lgAll,
          onTap: enabled ? onTap : null,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.s12),
            margin: const EdgeInsets.only(bottom: AppSpacing.s8),
            decoration: BoxDecoration(
              color: selected ? AppColors.primarySoft : AppColors.surface,
              borderRadius: AppRadius.lgAll,
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(icon, size: 22, color: tint),
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label, style: AppTextStyles.h4(AppColors.textPrimary)),
                      if (detail != null) ...<Widget>[
                        AppSpacing.h4,
                        Text(
                          detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingLabel != null) ...<Widget>[
                  Text(trailingLabel!, style: AppTextStyles.caption11(AppColors.success)),
                  AppSpacing.w8,
                ],
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? AppColors.primary : AppColors.textTertiary,
                      width: 1.8,
                    ),
                  ),
                  child: selected
                      ? Center(
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
