import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../utils/arabic_digits.dart';

/// Star rating. Read-only by default; pass [onChanged] to make it interactive.
class RatingStars extends StatelessWidget {
  const RatingStars({
    super.key,
    required this.rating,
    this.onChanged,
    this.size = 28,
    this.count = 5,
    this.showLabel = false,
    this.color,
  });

  final double rating;
  final ValueChanged<int>? onChanged;
  final double size;
  final int count;
  final bool showLabel;
  final Color? color;

  static const List<String> labels = <String>['ضعيف', 'مقبول', 'جيد', 'جيد جدًا', 'ممتاز'];

  @override
  Widget build(BuildContext context) {
    final bool interactive = onChanged != null;
    final Color starColor = color ?? AppColors.warning;
    return Semantics(
      label: 'التقييم ${ArabicDigits.format(rating)} من ${ArabicDigits.format(count)}',
      slider: interactive,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.ltr,
            children: List<Widget>.generate(count, (int index) {
              final bool filled = rating >= index + 1;
              final bool half = !filled && rating > index && rating < index + 1;
              final Widget star = Icon(
                filled
                    ? Icons.star_rounded
                    : half
                        ? Icons.star_half_rounded
                        : Icons.star_outline_rounded,
                size: size,
                color: filled || half ? starColor : AppColors.textTertiary,
              );
              if (!interactive) return Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: star);
              return Semantics(
                button: true,
                label: '${labels[index]} — ${ArabicDigits.format(index + 1)} نجوم',
                child: InkResponse(
                  key: ValueKey<String>('rating-star-${index + 1}'),
                  onTap: () => onChanged?.call(index + 1),
                  radius: size,
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: star),
                ),
              );
            }),
          ),
          if (showLabel && rating > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              labels[rating.round().clamp(1, 5) - 1],
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
