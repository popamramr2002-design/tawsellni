import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/handyman_models.dart';
import '../../../../core/format/numbers.dart';

/// Trade token to icon. The token is what the backend stores, so a new trade
/// added from the admin panel falls back to the generic handyman glyph instead
/// of breaking the build.
IconData handymanIcon(String token) => switch (token) {
      'plumbing' => Icons.plumbing_rounded,
      'electrical' => Icons.electrical_services_rounded,
      'ac' => Icons.ac_unit_rounded,
      'carpentry' => Icons.carpenter_rounded,
      'aluminium' => Icons.window_rounded,
      'painting' => Icons.format_paint_rounded,
      _ => Icons.handyman_rounded,
    };

/// Trade id to the ARB key of its name, so no screen hard-codes a trade label.
String handymanTradeKey(String tradeId) => switch (tradeId) {
      'plumbing' => 'tradePlumbing',
      'electrical' => 'tradeElectrical',
      'ac' => 'tradeAc',
      'carpentry' => 'tradeCarpentry',
      'aluminium' => 'tradeAluminium',
      'painting' => 'tradePainting',
      _ => 'drawer_handyman',
    };

/// The trade's glyph in a tinted square, with a dot that says whether he takes
/// work today.
class HandymanAvatar extends StatelessWidget {
  const HandymanAvatar({super.key, required this.handyman, this.size = 48});

  final Handyman handyman;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadius.mdAll,
          ),
          child: Icon(
            handymanIcon(handyman.tradeId),
            size: size * 0.48,
            color: AppColors.primaryDark,
          ),
        ),
        Positioned(
          bottom: -2,
          right: -2,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: handyman.available ? AppColors.success : AppColors.textTertiary,
              shape: BoxShape.circle,
              border: Border.all(color: theme.colorScheme.surface, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// Five stars and the number, because the number is what people compare.
class HandymanStars extends StatelessWidget {
  const HandymanStars({super.key, required this.rating, this.jobsDone});

  final double rating;
  final int? jobsDone;

  @override
  Widget build(BuildContext context) {
    final String count = jobsDone == null ? '' : ' • $jobsDone';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 1; i <= 5; i++)
          Icon(
            rating >= i
                ? Icons.star_rounded
                : rating >= i - 0.5
                    ? Icons.star_half_rounded
                    : Icons.star_border_rounded,
            size: 15,
            color: AppColors.warning,
          ),
        AppSpacing.w4,
        Text(
          '${rating.fmt(1)}$count',
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// One finished job: the photo when there is one, the trade glyph when there is
/// not, then what was done, where, when and for how much.
class HandymanWorkTile extends StatelessWidget {
  const HandymanWorkTile({super.key, required this.work, required this.tradeId});

  final HandymanWork work;
  final String tradeId;

  @override
  Widget build(BuildContext context) {
    final bool hasPhoto = work.photoUrl != null && work.photoUrl!.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: AppRadius.mdAll,
            child: hasPhoto
                ? CachedNetworkImage(
                    imageUrl: work.photoUrl!,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => _glyph(),
                  )
                : _glyph(),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(work.title, style: AppTextStyles.h4(AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  '${work.area} • ${Dates.dayShort(work.date)}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
            ),
          ),
          AppSpacing.w8,
          Text(Money.label(work.price), style: AppTextStyles.h4(AppColors.primaryDark)),
        ],
      ),
    );
  }

  Widget _glyph() => Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: AppRadius.mdAll,
        ),
        child: Icon(handymanIcon(tradeId), size: 24, color: AppColors.primaryDark),
      );
}
