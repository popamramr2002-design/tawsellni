import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_text_styles.dart';

/// The button roles a screen picks from, so nobody invents a fourth.
///
/// `primary` and `secondary` are the theme's own defaults (`app_theme.dart`):
/// a solid brand slab with a shadow, and a pill outline. They live there rather
/// than here because `FilledButton` and `OutlinedButton` already read them, and
/// a screen that just uses the widget gets the right shape without asking.
///
/// [danger] has no theme slot, which is exactly how destructive actions ended up
/// painted in whatever colour the screen's author had in mind. It is filled, not
/// outlined: an outline is the secondary shape, and deleting a dish should not
/// look like the quieter of two choices.
class AppButtons {
  const AppButtons._();

  /// A destructive action: filled, in the danger colour, same height and radius
  /// as the primary so a confirm row reads as one row.
  static ButtonStyle danger() => FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s24,
          vertical: AppSpacing.s16,
        ),
        backgroundColor: AppColors.danger,
        foregroundColor: AppColors.onDanger,
        textStyle: AppTextStyles.h3(AppColors.onDanger),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      );

  /// The quiet version of a destructive action, for a row where delete sits
  /// beside something else and must not shout first.
  static ButtonStyle dangerQuiet() => OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s24,
          vertical: AppSpacing.s16,
        ),
        foregroundColor: AppColors.danger,
        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5), width: 1.5),
        textStyle: AppTextStyles.h4(AppColors.danger),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
      );
}
