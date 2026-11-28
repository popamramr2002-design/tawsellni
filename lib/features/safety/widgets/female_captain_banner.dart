import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../data/safety_settings.dart';
import '../providers/safety_providers.dart';

/// DEBT-033, rider side: «سائقات فقط» used to be one-way — the rider could turn
/// it on and then wait forever, because nothing said whether a female-verified
/// captain was around. The database still owns the rule (0043 rejects a male
/// captain at accept time); this banner only tells the truth *before* booking.
///
/// Three states, and each one is different information for the rider:
///
///   * preference off, or the count failed → nothing at all (a banner is only
///     justified when the preference narrows the fleet);
///   * preference on, one or more eligible → «X سائقة متاحة الآن»;
///   * preference on, zero → «لا سائقات متاحات» plus a way out: the ride is
///     still created (product decision, 0043), so cancelling the preference is
///     the rider's only lever, and it must be one tap away.
class FemaleCaptainBanner extends ConsumerWidget {
  const FemaleCaptainBanner({
    super.key,
    required this.from,
    required this.enabled,
  });

  /// Pickup point — the same coordinates `count_eligible_captains` is asked
  /// about, so the number matches who could actually reach the rider.
  final RidePlace? from;

  /// The rider's `female_driver_only` switch, read once by the screen so the
  /// banner and the booking share one decision.
  final bool enabled;

  static const String bannerKey = 'female-captain-banner';
  static const String emptyKey = 'female-captain-empty';
  static const String cancelKey = 'female-captain-cancel';
  static const String countKey = 'female-captain-count';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RidePlace? origin = from;
    if (!enabled || origin == null) return const SizedBox.shrink();

    final AsyncValue<int?> async = ref.watch(
      captainAvailabilityProvider(
        (lat: origin.lat, lng: origin.lng, femaleOnly: true),
      ),
    );
    final int? count = async.valueOrNull;
    // Loading and failure both render nothing: a spinner that turns into a
    // warning two seconds later is worse than a calm empty space.
    if (count == null) return const SizedBox.shrink();

    if (count > 0) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s12),
        child: Semantics(
          container: true,
          liveRegion: true,
          // The inner Text would otherwise be read as well and the count would
          // be announced twice.
          excludeSemantics: true,
          label: '$count سائقة متاحة الآن',
          child: Container(
            key: const ValueKey<String>(bannerKey),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s8,
            ),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.10),
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.female_rounded, size: 18, color: AppColors.success),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    count == 1
                        ? 'سائقة واحدة متاحة الآن'
                        : '$count سائقات متاحات الآن',
                    key: const ValueKey<String>(countKey),
                    style: AppTextStyles.caption11(AppColors.success),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: Semantics(
        container: true,
        liveRegion: true,
        // The cancel button keeps its own semantics: only the text is replaced
        // by this label, so the way out stays reachable for a screen reader.
        excludeSemantics: false,
        label: 'لا سائقات متاحات الآن، وقد يطول الانتظار',
        child: Container(
          key: const ValueKey<String>(emptyKey),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: AppSpacing.s8,
          ),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.10),
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.hourglass_empty_rounded, size: 18, color: AppColors.warning),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'لا سائقات متاحات — قد يطول الانتظار',
                  style: AppTextStyles.caption11(AppColors.warning),
                ),
              ),
              TextButton(
                key: const ValueKey<String>(cancelKey),
                onPressed: () => ref
                    .read(safetyControllerProvider.notifier)
                    .toggle(SafetyToggle.femaleDriverOnly),
                child: const Text('إلغاء التفضيل'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
