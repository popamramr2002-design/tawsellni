import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';

/// `/home`'s top block: where the rider is starting from, the live order if
/// there is one, and one question.
///
/// It is a widget of its own so the whole block can be swapped (a "where to?"
/// field, a map-first bar) without touching the rail or the planned cards below.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.greeting,
    required this.address,
    required this.addressHint,
    required this.onAddressTap,
    required this.question,
    this.activeOrder,
    this.roleLabel,
  });

  /// `homeGreeting` already filled with the rider's name — one small line, the
  /// warmth the mock had, without becoming a second headline.
  final String greeting;

  /// The pickup the rider already chose, or null when they have not chosen one.
  final String? address;

  /// Shown instead of [address] while nothing is picked.
  final String addressHint;

  /// Opens the screen where the address is actually picked.
  final VoidCallback onAddressTap;

  /// The one contextual question.
  final String question;

  /// The live-order card, which belongs above the question, not below it.
  final Widget? activeOrder;

  /// The role the account is acting in, drawn as a chip beside the name —
  /// «مرحبًا عمرو عبد السميع [راكب]». It names the role, never the person: the
  /// name itself comes from `users.name` and carries no role word in it.
  final String? roleLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool hasAddress = (address ?? '').trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Flexible(
              child: Text(
                greeting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ),
            if ((roleLabel ?? '').trim().isNotEmpty) ...<Widget>[
              AppSpacing.w8,
              Container(
                key: const ValueKey<String>('home-role-chip'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s8,
                  vertical: AppSpacing.s2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.pillAll,
                ),
                child: Text(
                  roleLabel!.trim(),
                  style: AppTextStyles.caption11Bold(AppColors.primaryDark),
                ),
              ),
            ],
          ],
        ),
        AppSpacing.h8,
        Material(
          color: AppColors.surface,
          borderRadius: AppRadius.pillAll,
          child: InkWell(
            key: const ValueKey<String>('home-address'),
            borderRadius: AppRadius.pillAll,
            onTap: onAddressTap,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s10,
              ),
              decoration: BoxDecoration(
                borderRadius: AppRadius.pillAll,
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    hasAddress ? Icons.place_rounded : Icons.my_location_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      hasAddress ? address!.trim() : addressHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: hasAddress
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontWeight: hasAddress ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: AppColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (activeOrder != null) ...<Widget>[
          AppSpacing.h12,
          activeOrder!,
        ],
        AppSpacing.h16,
        Text(
          question,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            height: 1.3,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
