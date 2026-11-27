import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

enum AppToastTone { success, error, info, warning }

extension AppToastToneX on AppToastTone {
  Color get color => switch (this) {
        AppToastTone.success => AppColors.success,
        AppToastTone.error => AppColors.danger,
        AppToastTone.info => AppColors.primary,
        AppToastTone.warning => AppColors.warning,
      };

  IconData get icon => switch (this) {
        AppToastTone.success => Icons.check_circle_rounded,
        AppToastTone.error => Icons.error_rounded,
        AppToastTone.info => Icons.info_rounded,
        AppToastTone.warning => Icons.warning_amber_rounded,
      };
}

/// Consistent toast for confirmations and errors.
class AppToast {
  const AppToast._();

  static void show(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey<String>('app-toast'),
          duration: duration,
          backgroundColor: AppColors.textPrimary,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          behavior: SnackBarBehavior.floating,
          content: Semantics(
            liveRegion: true,
            label: message,
            child: Row(
              children: <Widget>[
                Icon(tone.icon, size: 20, color: tone.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: AppTextStyles.body13(Colors.white),
                  ),
                ),
              ],
            ),
          ),
          action: actionLabel == null
              ? null
              : SnackBarAction(
                  label: actionLabel,
                  textColor: AppColors.secondary,
                  onPressed: onAction ?? () {},
                ),
        ),
      );
  }

  static void success(BuildContext context, String message) =>
      show(context, message, tone: AppToastTone.success);

  static void error(BuildContext context, String message) =>
      show(context, message, tone: AppToastTone.error);
}
