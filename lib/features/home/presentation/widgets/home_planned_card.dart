import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_card.dart';
import 'home_service_rail.dart' show ServiceGlyph;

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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: ValueKey<String>('home-card-$id'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s12,
      ),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          ServiceGlyph(icon: icon, colorTheme: colorTheme, imageUrl: imageUrl),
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
          const Icon(
            Icons.chevron_left_rounded,
            size: 20,
            color: AppColors.textTertiary,
          ),
        ],
      ),
    );
  }
}
