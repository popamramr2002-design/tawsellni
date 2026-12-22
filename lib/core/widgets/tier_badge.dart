import 'package:material_ui/material_ui.dart';

import '../logic/tier_detector.dart';
import '../theme/app_radius.dart';
import '../theme/app_text_styles.dart';
import '../theme/tier_palette.dart';

/// Pill that names the ride tier. Colours are fixed semantics:
/// green = داخل الحي، blue = بين الأحياء، orange = بين المحافظات.
///
/// Step 5 maps `RideTier` onto the three named constructors.
class TierBadge extends StatelessWidget {
  const TierBadge({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
    this.animate = true,
    this.compact = false,
  });

  TierBadge.intra({Key? key, String label = 'داخل الحي', bool animate = true, bool compact = false})
      : this(
          key: key,
          label: label,
          background: TierColorSettings.current.intraBg,
          foreground: TierColorSettings.current.intraFg,
          icon: Icons.home_work_rounded,
          animate: animate,
          compact: compact,
        );

  TierBadge.inter({Key? key, String label = 'بين الأحياء', bool animate = true, bool compact = false})
      : this(
          key: key,
          label: label,
          background: TierColorSettings.current.interBg,
          foreground: TierColorSettings.current.interFg,
          icon: Icons.location_city_rounded,
          animate: animate,
          compact: compact,
        );

  TierBadge.travel({Key? key, String label = 'بين المحافظات', bool animate = true, bool compact = false})
      : this(
          key: key,
          label: label,
          background: TierColorSettings.current.travelBg,
          foreground: TierColorSettings.current.travelFg,
          icon: Icons.map_rounded,
          animate: animate,
          compact: compact,
        );

  /// Reads the admin-editable tier palette (`app_settings.tier_color_*`).
  ///
  /// The `const` named constructors keep the fixed brand semantics; this one is
  /// for screens that show a detected tier, so a dashboard colour change lands
  /// without editing a widget.
  TierBadge.tier(
    RideTier tier, {
    Key? key,
    String? label,
    bool animate = true,
    bool compact = false,
  }) : this(
          key: key,
          label: label ?? tier.label,
          background: TierColorSettings.current.backgroundFor(tier),
          foreground: TierColorSettings.current.foregroundFor(tier),
          icon: switch (tier) {
            RideTier.intra => Icons.home_work_rounded,
            RideTier.inter => Icons.location_city_rounded,
            RideTier.travel => Icons.map_rounded,
          },
          animate: animate,
          compact: compact,
        );

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final bool animate;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Widget badge = Container(
      key: ValueKey<String>('tier-badge-$label'),
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: foreground.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: compact ? 12 : 14, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: (compact ? AppTextStyles.micro9(foreground) : AppTextStyles.caption11(foreground))
                .copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );

    if (!animate) return badge;
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('tier-badge-anim-$label'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (BuildContext context, double value, Widget? child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.scale(scale: 0.9 + 0.1 * value, alignment: AlignmentDirectional.centerStart, child: child),
      ),
      child: badge,
    );
  }
}
