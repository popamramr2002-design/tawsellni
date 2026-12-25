import 'package:material_ui/material_ui.dart';

import '../theme/app_buttons.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';

/// The brand call-to-action: the theme's primary, used for the single most
/// important action on a screen.
class PrimaryButton extends StatefulWidget {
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
  State<PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<PrimaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool canPress = widget.enabled && !widget.loading && widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: canPress,
      label: widget.semanticLabel ?? widget.label,
      child: GestureDetector(
        onTapDown: canPress ? (_) => setState(() => _pressed = true) : null,
        onTapUp: canPress ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: canPress ? () => setState(() => _pressed = false) : null,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: SizedBox(
            width: widget.expand ? double.infinity : null,
            height: widget.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: canPress
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        // The theme's own brand ramp: the old hard-coded orange
                        // survived here after the palette moved, which is how a
                        // brown app ended up with orange calls to action.
                        colors: <Color>[AppColors.primary, AppColors.primaryDark],
                      )
                    : null,
                color: canPress ? null : AppColors.disabledFill,
                borderRadius: const BorderRadius.all(Radius.circular(16)),
                boxShadow: canPress
                    ? <BoxShadow>[
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.30),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: const BorderRadius.all(Radius.circular(16)),
                child: InkWell(
                  key: ValueKey<String>('primary-button-${widget.label}'),
                  onTap: canPress ? widget.onPressed : null,
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                  child: Center(
                    child: widget.loading
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (widget.icon != null) ...<Widget>[
                                Icon(widget.icon, size: 19,
                                    color: canPress ? AppColors.onPrimary : AppColors.disabledText),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  widget.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.h4(
                                      canPress ? AppColors.onPrimary : AppColors.disabledText),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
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

/// The quiet version of a destructive action: outlined, in the danger colour.
///
/// `AppButtons.dangerQuiet()` has been in the theme since the delete row needed
/// it; a screen that spells its own `OutlinedButton.styleFrom` next to a primary
/// is the fourth button the roles exist to prevent.
class QuietDangerButton extends StatelessWidget {
  const QuietDangerButton({
    super.key,
    required this.label,
    this.onPressed,
    this.height = 46,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: SizedBox(
        width: expand ? double.infinity : null,
        height: height,
        child: OutlinedButton(
          key: ValueKey<String>('quiet-danger-$label'),
          onPressed: onPressed,
          style: AppButtons.dangerQuiet().copyWith(
            minimumSize: WidgetStatePropertyAll<Size>(Size(0, height)),
          ),
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
