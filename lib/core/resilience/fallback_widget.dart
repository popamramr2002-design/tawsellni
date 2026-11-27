import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// The "limited mode" banner (F8.3).
///
/// Shown above content that is still usable but degraded: cached prices while a
/// refresh fails, a trip whose live channel dropped but whose last snapshot is
/// valid, a list that came from the local cache. It replaces the blank error
/// screen for data the user can still act on — and always offers the retry.
class DegradedBanner extends StatelessWidget {
  const DegradedBanner({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'إعادة المحاولة',
    this.showRetry = true,
  });

  static const String bannerKey = 'degraded-banner';
  static const String retryKey = 'degraded-banner-retry';

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final bool showRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'وضع محدود: $message',
      child: Container(
        key: const ValueKey<String>(bannerKey),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.warning),
            AppSpacing.w8,
            Expanded(
              child: Text(
                'وضع محدود: $message',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (showRetry && onRetry != null)
              TextButton(
                key: const ValueKey<String>(retryKey),
                onPressed: onRetry,
                child: Text(retryLabel),
              ),
          ],
        ),
      ),
    );
  }
}
