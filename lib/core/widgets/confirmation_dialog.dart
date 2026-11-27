import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Yes/no dialog with a destructive variant (cancel ride, delete account…).
///
/// `show` returns `true` only when the user confirms.
class ConfirmationDialog extends StatelessWidget {
  const ConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'تأكيد',
    this.cancelLabel = 'إلغاء',
    this.destructive = false,
    this.icon,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;
  final IconData? icon;

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'تأكيد',
    String cancelLabel = 'إلغاء',
    bool destructive = false,
    IconData? icon,
    bool dismissible = true,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      barrierDismissible: dismissible,
      builder: (BuildContext context) => ConfirmationDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        destructive: destructive,
        icon: icon,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = destructive ? AppColors.danger : AppColors.primary;
    return AlertDialog(
      key: const ValueKey<String>('confirmation-dialog'),
      title: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.s8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(icon ?? (destructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded),
                size: 22, color: accent),
          ),
          const SizedBox(width: AppSpacing.s12),
          Expanded(child: Text(title, style: AppTextStyles.h3(AppColors.textPrimary))),
        ],
      ),
      content: Text(message, style: AppTextStyles.body13(AppColors.textSecondary)),
      actionsPadding: const EdgeInsets.fromLTRB(AppSpacing.s16, 0, AppSpacing.s16, AppSpacing.s16),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('confirmation-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.textSecondary,
            minimumSize: const Size(0, 44),
          ),
          child: Text(cancelLabel, style: AppTextStyles.h4(AppColors.textSecondary)),
        ),
        FilledButton(
          key: const ValueKey<String>('confirmation-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20),
            shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          ),
          child: Text(confirmLabel, style: AppTextStyles.h4(Colors.white)),
        ),
      ],
    );
  }
}
