import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_card.dart';
import 'home_service_rail.dart' show ServiceGlyph, ServicePhoto;

/// A planned product: booked ahead, priced differently, not a car in minutes.
///
/// It is deliberately a wide card and never a tile in the on-demand rail, so a
/// monthly school subscription never reads like something that arrives in half
/// an hour.
class HomePlannedCard extends StatelessWidget {
  const HomePlannedCard({
    super.key,
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colorTheme,
    this.imageUrl,
    this.glyphSize = 44,
    required this.onTap,
  });

  /// `home-card-<id>` — the key the widget tests and the preview tooling use.
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String colorTheme;
  final String? imageUrl;
  final VoidCallback onTap;

  /// The fallback glyph's box, used only when the card has no photograph.
  final double glyphSize;

  /// The photograph's box on a wide card. 96 reads as a picture at arm's
  /// length on a phone, which is the point of item 21's «same size».
  static const double plannedPhotoSize = 96;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>('home-card-$id'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s16,
      ),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          // A photograph on a wide card is a picture, not a chip: a square the
          // size of the card's text block, filled edge to edge and clipped to
          // the same corners as everything else.
          if (imageUrl != null && imageUrl!.trim().isNotEmpty)
            ClipRRect(
              borderRadius: AppRadius.mdAll,
              child: ServicePhoto(url: imageUrl!, size: plannedPhotoSize),
            )
          else
            ServiceGlyph(
              icon: icon,
              colorTheme: colorTheme,
              size: glyphSize,
            ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (subtitle.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          AppSpacing.w8,
          // `chevron_left_rounded` carries `matchTextDirection: true`, so in
          // this RTL screen Flutter mirrors it and it points right — backwards
          // for the reading direction and the opposite of the approved design,
          // which carries «‹» at the left edge. Pinning the icon's direction to
          // LTR draws the glyph as drawn.
          Icon(
            Icons.chevron_left_rounded,
            size: 20,
            color: AppColors.textTertiary,
            textDirection: TextDirection.ltr,
          ),
        ],
      ),
    );
  }
}
