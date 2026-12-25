import 'package:material_ui/material_ui.dart';

import '../errors/app_exception.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

export 'app_card.dart';

/// Primary action button with an inline loading indicator.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.icon,
    this.expand = true,
    this.tone = AppButtonTone.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool expand;
  final AppButtonTone tone;

  @override
  Widget build(BuildContext context) {
    final Color background = switch (tone) {
      AppButtonTone.primary => AppColors.primary,
      AppButtonTone.success => AppColors.accent,
      AppButtonTone.danger => AppColors.danger,
      AppButtonTone.neutral => Theme.of(context).colorScheme.surfaceContainerHighest,
    };
    // On-primary is near-white in light mode and the theme's dark neutral in
    // dark mode, which is exactly what a filled success chip needs too; danger
    // carries its own on-danger.
    final Color foreground = switch (tone) {
      AppButtonTone.primary || AppButtonTone.success => AppColors.onPrimary,
      AppButtonTone.danger => AppColors.onDanger,
      AppButtonTone.neutral => Theme.of(context).colorScheme.onSurface,
    };

    final Widget child = loading
        ? SizedBox(
            height: 22,
            width: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: foreground),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 20, color: foreground),
                AppSpacing.w8,
              ],
              Flexible(
                child: Text(
                  label,
                  style: AppTypography.textTheme(foreground, foreground)
                      .labelLarge
                      ?.copyWith(color: foreground),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    return SizedBox(
      width: expand ? double.infinity : null,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(backgroundColor: background, foregroundColor: foreground),
        child: child,
      ),
    );
  }
}

enum AppButtonTone { primary, success, danger, neutral }

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.subtitle,
    this.padding = const EdgeInsets.only(bottom: AppSpacing.sm),
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleMedium),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Pill badge used for statuses, discounts and document states.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.filled = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final Color color = this.color ?? AppColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
        border: filled ? null : Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: filled ? Colors.white : color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: filled ? Colors.white : color,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
          ),
        ],
      ),
    );
  }
}

/// Loading / empty / error state with a retry action. Used by every data screen.
class StateViews extends StatelessWidget {
  const StateViews._(this._child);

  factory StateViews.loading({String? label}) => StateViews._(LoadingView(label: label));

  factory StateViews.empty({
    required String title,
    String? message,
    IconData icon = Icons.inbox_rounded,
    String? actionLabel,
    VoidCallback? onAction,
  }) =>
      StateViews._(
        EmptyView(title: title, message: message, icon: icon, actionLabel: actionLabel, onAction: onAction),
      );

  factory StateViews.error({required Object error, VoidCallback? onRetry}) => StateViews._(
        ErrorView(message: AppErrors.message(error), onRetry: onRetry),
      );

  final Widget _child;

  @override
  Widget build(BuildContext context) => Center(child: _child);
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const SizedBox(
          height: 30,
          width: 30,
          child: CircularProgressIndicator(strokeWidth: 2.6),
        ),
        if (label != null) ...<Widget>[
          AppSpacing.h12,
          Text(label!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_rounded,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.lgAll,
            ),
            child: Icon(icon, size: 34, color: AppColors.primary),
          ),
          AppSpacing.h16,
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          if (message != null) ...<Widget>[
            AppSpacing.h8,
            Text(message!, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          ],
          if (actionLabel != null) ...<Widget>[
            AppSpacing.h16,
            AppButton(
              label: actionLabel!,
              onPressed: onAction,
              expand: false,
            ),
          ],
        ],
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 40, color: AppColors.danger),
          AppSpacing.h12,
          Text(message, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          if (onRetry != null) ...<Widget>[
            AppSpacing.h16,
            AppButton(
              label: 'إعادة المحاولة',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
              expand: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// Skeleton placeholder used while lists load, so screens never flash empty.
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.itemCount = 3, this.height = 74});

  final int itemCount;
  final double height;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Column(
          children: List<Widget>.generate(
            widget.itemCount,
            (int index) => Container(
              height: widget.height,
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              decoration: BoxDecoration(
                color: Color.lerp(base, Colors.white, 0.25 + _controller.value * 0.3),
                borderRadius: AppRadius.mdAll,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Small key/value row used across detail screens.
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
  });

  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
            AppSpacing.w8,
          ],
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// White circular button floating over a map (close, recenter, …).
class MapCircleButton extends StatelessWidget {
  const MapCircleButton({super.key, required this.icon, required this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final Widget button = Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(icon, size: 20, color: AppColors.textPrimary),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// The small rounded grab handle at the top of a bottom sheet / rounded panel.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 42,
        height: 4,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: AppColors.border,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// A pickup / drop-off / stop line: colored dot (or icon) plus wrapping text.
class EndpointText extends StatelessWidget {
  const EndpointText({
    super.key,
    required this.color,
    required this.text,
    this.icon,
    this.maxLines = 2,
    this.style,
  });

  final Color color;
  final String text;
  final IconData? icon;
  final int maxLines;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        if (icon != null)
          Icon(icon, size: 13, color: color)
        else
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        AppSpacing.w8,
        Expanded(
          child: Text(
            text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style ?? Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

/// Shared "why are you cancelling?" bottom sheet; returns the chosen reason.
class ReasonPickerSheet extends StatelessWidget {
  const ReasonPickerSheet({
    super.key,
    required this.title,
    required this.note,
    required this.reasons,
  });

  final String title;
  final String note;
  final List<String> reasons;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String note,
    required List<String> reasons,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) =>
          ReasonPickerSheet(title: title, note: note, reasons: reasons),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: AppSpacing.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: theme.textTheme.titleLarge),
            AppSpacing.h8,
            Text(note, style: theme.textTheme.bodySmall),
            AppSpacing.h12,
            ...reasons.map(
              (String reason) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(reason),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => Navigator.of(context).pop(reason),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void showAppSnack(
  BuildContext context,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.danger : null,
        // A refusal that can be fixed in one tap carries that tap with it. A
        // sentence alone sends the person hunting for the control it is about.
        action: actionLabel != null && onAction != null
            ? SnackBarAction(label: actionLabel, onPressed: onAction)
            : null,
      ),
    );
}
