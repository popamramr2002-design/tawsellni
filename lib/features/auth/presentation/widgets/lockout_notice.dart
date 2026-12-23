import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/login_rules.dart';

/// The sentence a temporary lockout shows, with the wait counting down.
///
/// It says how long, because «حاول بعدين» is not something a person can act on.
/// Under a minute it counts in seconds; above that in whole minutes, rounded up.
/// The number comes from the server's `retry_after`; nothing here invents one.
class LockoutNotice extends StatelessWidget {
  const LockoutNotice({super.key, required this.remainingSeconds});

  final int remainingSeconds;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool inSeconds = remainingSeconds < 60;
    final String message = inSeconds
        ? context.l10n.t('authLockedSeconds', <String, Object?>{
            'n': Numbers.number(remainingSeconds.clamp(1, 59)),
          })
        : context.l10n.t('authLockedMinutes', <String, Object?>{
            'n': Numbers.number(LoginRules.waitMinutes(remainingSeconds)),
          });

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s10,
      ),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.08),
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.timer_outlined, size: 18, color: AppColors.danger),
          AppSpacing.w8,
          Expanded(
            child: Text(
              message,
              key: const ValueKey<String>('lockout-notice'),
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
  }
}
