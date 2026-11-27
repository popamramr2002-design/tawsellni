import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

/// Empty list / no-data state with an optional call to action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_rounded,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: message == null ? title : '$title. $message',
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.s24, vertical: compact ? AppSpacing.s16 : AppSpacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: EdgeInsets.all(compact ? AppSpacing.s12 : AppSpacing.s16),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.xxlAll,
              ),
              child: Icon(icon, size: compact ? 28 : 36, color: AppColors.primary),
            ),
            AppSpacing.h16,
            Text(title, textAlign: TextAlign.center, style: AppTextStyles.h3(AppColors.textPrimary)),
            if (message != null) ...<Widget>[
              AppSpacing.h8,
              Text(message!, textAlign: TextAlign.center, style: AppTextStyles.body13(AppColors.textSecondary)),
            ],
            if (actionLabel != null) ...<Widget>[
              AppSpacing.h16,
              FilledButton(
                key: const ValueKey<String>('empty-state-action'),
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20),
                  backgroundColor: AppColors.secondary,
                  foregroundColor: Colors.white,
                  shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
                ),
                child: Text(actionLabel!, style: AppTextStyles.h4(Colors.white)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shimmering placeholder cards shown while a list is loading.
class LoadingSkeleton extends StatefulWidget {
  const LoadingSkeleton({super.key, this.itemCount = 3, this.height = 74, this.padding = AppSpacing.page});

  final int itemCount;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton> with SingleTickerProviderStateMixin {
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
    return Semantics(
      label: 'جارٍ التحميل',
      child: Padding(
        padding: widget.padding,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, Widget? child) => Column(
            children: List<Widget>.generate(
              widget.itemCount,
              (int index) => Container(
                key: ValueKey<String>('skeleton-$index'),
                height: widget.height,
                margin: const EdgeInsets.only(bottom: AppSpacing.s12),
                decoration: BoxDecoration(
                  color: Color.lerp(base, Colors.white, 0.25 + _controller.value * 0.3),
                  borderRadius: AppRadius.lgAll,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Error state with a retry action.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry, this.title = 'تعذّر التحميل'});

  final String message;
  final String title;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title. $message',
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.s16),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: AppRadius.xxlAll,
              ),
              child: Icon(Icons.cloud_off_rounded, size: 34, color: AppColors.danger),
            ),
            AppSpacing.h16,
            Text(title, textAlign: TextAlign.center, style: AppTextStyles.h3(AppColors.textPrimary)),
            AppSpacing.h8,
            Text(message, textAlign: TextAlign.center, style: AppTextStyles.body13(AppColors.textSecondary)),
            if (onRetry != null) ...<Widget>[
              AppSpacing.h16,
              RetryButton(onRetry: onRetry!),
            ],
          ],
        ),
      ),
    );
  }
}

/// Standalone retry button, also usable inside custom error layouts.
class RetryButton extends StatelessWidget {
  const RetryButton({super.key, required this.onRetry, this.label = 'إعادة المحاولة'});

  final VoidCallback onRetry;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: OutlinedButton.icon(
        key: const ValueKey<String>('retry-button'),
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: Text(label, style: AppTextStyles.h4(AppColors.primary)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: BorderSide(color: AppColors.border),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        ),
      ),
    );
  }
}
