import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

/// Orange call-to-action used for the single most important action on a screen.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = 52,
    this.enabled = true,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final double height;
  final bool enabled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final bool canPress = enabled && !loading && onPressed != null;
    return Semantics(
      button: true,
      enabled: canPress,
      label: semanticLabel ?? label,
      child: SizedBox(
        width: expand ? double.infinity : null,
        height: height,
        child: FilledButton(
          key: ValueKey<String>('primary-button-$label'),
          onPressed: canPress ? onPressed : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.secondary,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.border,
            disabledForegroundColor: AppColors.textTertiary,
            textStyle: AppTextStyles.h4(Colors.white),
            shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          ),
          child: loading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Icon(icon, size: 19, color: Colors.white),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h4(Colors.white),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Outlined navy button: secondary action next to a [PrimaryButton].
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = true,
    this.height = 48,
    this.enabled = true,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final double height;
  final bool enabled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final bool canPress = enabled && onPressed != null;
    return Semantics(
      button: true,
      enabled: canPress,
      label: semanticLabel ?? label,
      child: SizedBox(
        width: expand ? double.infinity : null,
        height: height,
        child: OutlinedButton(
          key: ValueKey<String>('secondary-button-$label'),
          onPressed: canPress ? onPressed : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            disabledForegroundColor: AppColors.textTertiary,
            side: BorderSide(color: canPress ? AppColors.primary : AppColors.border, width: 1.4),
            textStyle: AppTextStyles.h4(AppColors.primary),
            shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h4(canPress ? AppColors.primary : AppColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text-only action for low-emphasis links ("تجاهل"، "لاحقًا").
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.color,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final Color foreground = color ?? AppColors.secondary;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel ?? label,
      child: TextButton(
        key: ValueKey<String>('ghost-button-$label'),
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: foreground,
          textStyle: AppTextStyles.h4(foreground),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 44),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 17, color: foreground),
              const SizedBox(width: 6),
            ],
            Text(label, style: AppTextStyles.h4(foreground)),
          ],
        ),
      ),
    );
  }
}
