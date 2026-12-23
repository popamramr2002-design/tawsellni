import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'app_card.dart';
import 'buttons.dart';
import '../format/numbers.dart';

/// Tappable service entry: icon tile + title + subtitle + optional badge.
class ServiceCard extends StatelessWidget {
  const ServiceCard({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.color,
    this.badge,
    this.onTap,
    this.enabled = true,
    this.compact = false,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final Color? color;
  final String? badge;
  final VoidCallback? onTap;
  final bool enabled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color tint = color ?? AppColors.primary;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: subtitle == null ? title : '$title. $subtitle',
        child: AppCard(
          key: ValueKey<String>('service-card-$title'),
          onTap: enabled ? onTap : null,
          padding: EdgeInsets.all(compact ? AppSpacing.s12 : AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      borderRadius: AppRadius.mdAll,
                    ),
                    child: Icon(icon, size: compact ? 20 : 24, color: tint),
                  ),
                  const Spacer(),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.secondarySoft,
                        borderRadius: AppRadius.pillAll,
                      ),
                      child: Text(
                        badge!,
                        style: AppTextStyles.micro9(AppColors.secondary).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
              AppSpacing.h12,
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h4(AppColors.textPrimary),
              ),
              if (subtitle != null) ...<Widget>[
                AppSpacing.h4,
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Price summary card: big amount, optional original price and footnote.
class PriceCard extends StatelessWidget {
  const PriceCard({
    super.key,
    required this.label,
    required this.amount,
    this.currency = 'ج.م',
    this.originalAmount,
    this.caption,
    this.highlighted = true,
    this.actionLabel,
    this.onAction,
  });

  final String label;
  final double amount;
  final String currency;
  final double? originalAmount;
  final String? caption;
  final bool highlighted;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('price-card'),
      color: highlighted ? AppColors.primary : null,
      borderColor: highlighted ? AppColors.primary : null,
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: AppTextStyles.caption11(highlighted ? Colors.white70 : AppColors.textSecondary),
          ),
          AppSpacing.h8,
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Flexible(
                child: Text(
                  Numbers.number(amount, decimals: amount % 1 == 0 ? 0 : 2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.display32(highlighted ? Colors.white : AppColors.textPrimary),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  currency,
                  style: AppTextStyles.h4(highlighted ? Colors.white70 : AppColors.textSecondary),
                ),
              ),
              const Spacer(),
              if (originalAmount != null && originalAmount! > amount)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${originalAmount!.fmt(0)} $currency',
                    style: AppTextStyles.caption11(
                      highlighted ? Colors.white60 : AppColors.textTertiary,
                    ).copyWith(decoration: TextDecoration.lineThrough),
                  ),
                ),
            ],
          ),
          if (caption != null) ...<Widget>[
            AppSpacing.h8,
            Text(
              caption!,
              style: AppTextStyles.caption11(highlighted ? Colors.white70 : AppColors.textSecondary),
            ),
          ],
          if (actionLabel != null && onAction != null) ...<Widget>[
            AppSpacing.h12,
            SecondaryButton(label: actionLabel!, onPressed: onAction, height: 44),
          ],
        ],
      ),
    );
  }
}
