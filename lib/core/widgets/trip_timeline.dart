import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';

class TripTimelineStep {
  const TripTimelineStep({
    required this.label,
    this.time,
    this.subtitle,
    this.done = false,
    this.active = false,
  });

  final String label;
  final String? subtitle;
  final String? time;
  final bool done;
  final bool active;

  bool get reached => done || active;
}

/// Vertical timeline for ride / shipment / school-trip progress.
class TripTimeline extends StatelessWidget {
  const TripTimeline({super.key, required this.steps, this.compact = false});

  final List<TripTimelineStep> steps;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'مراحل الرحلة: ${steps.map((TripTimelineStep s) => s.label).join('، ')}',
      child: Column(
        key: const ValueKey<String>('trip-timeline'),
        children: <Widget>[
          for (int i = 0; i < steps.length; i++)
            _TimelineRow(
              step: steps[i],
              isLast: i == steps.length - 1,
              compact: compact,
            ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.step, required this.isLast, required this.compact});

  final TripTimelineStep step;
  final bool isLast;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color activeColor = step.active ? AppColors.secondary : AppColors.success;
    final Color dotColor = step.reached ? activeColor : AppColors.textTertiary;
    final double dotSize = compact ? 14 : 18;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: dotSize + 8,
            child: Column(
              children: <Widget>[
                Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    color: step.reached ? dotColor : AppColors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: dotColor, width: 2),
                  ),
                  child: step.done
                      ? Icon(Icons.check_rounded, size: dotSize * 0.62, color: Colors.white)
                      : null,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: step.done ? AppColors.success.withValues(alpha: 0.45) : AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : (compact ? AppSpacing.s16 : AppSpacing.s24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          step.label,
                          style: AppTextStyles.h4(
                            step.active
                                ? AppColors.secondary
                                : step.reached
                                    ? AppColors.textPrimary
                                    : AppColors.textTertiary,
                          ),
                        ),
                      ),
                      if (step.time != null)
                        Text(step.time!, style: AppTextStyles.micro9(AppColors.textSecondary)),
                    ],
                  ),
                  if (step.subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(step.subtitle!, style: AppTextStyles.caption11(AppColors.textSecondary)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
