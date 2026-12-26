import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_text_styles.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/brand_marks.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/entities/market_models.dart';
import '../../../../core/format/numbers.dart';

/// Product tile: generated gradient artwork (no third-party imagery), price per unit,
/// discount badge and a single-tap add button.
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.onAdd,
    this.qty = 0,
  });

  final MarketProduct product;
  final VoidCallback onAdd;
  final int qty;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool soldOut = product.stock <= 0;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.md)),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: <Color>[
                            _tint(product.name).withValues(alpha: 0.22),
                            _tint(product.name).withValues(alpha: 0.06),
                          ],
                        ),
                      ),
                      child: (product.imageUrl ?? '').isEmpty
                          ? Center(
                              child: Icon(
                                _iconFor(product.categoryName),
                                size: 40,
                                color: _tint(product.name),
                              ),
                            )
                          // Admin-uploaded product photo wins over the generated
                          // illustration; a broken URL falls back to it.
                          : Image.network(
                              product.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Center(
                                child: Icon(
                                  _iconFor(product.categoryName),
                                  size: 40,
                                  color: _tint(product.name),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                if (product.discount > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.danger,
                        borderRadius: AppRadius.pillAll,
                      ),
                      child: Text(
                        '-${product.discount.fmt(0)}%',
                        style: const TextStyle(
                          fontFamily: AppTextStyles.fontFamily,
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                if (soldOut)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.7),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.md)),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'غير متوفر',
                        style: theme.textTheme.labelMedium?.copyWith(color: AppColors.danger),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xs, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
                if ((product.description ?? '').isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    product.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Text(
                      '${product.finalPrice.fmt(0)} ج.م',
                      style: theme.textTheme.titleSmall?.copyWith(color: AppColors.primaryDark),
                    ),
                    if (product.discount > 0) ...<Widget>[
                      const SizedBox(width: 4),
                      Text(
                        product.price.fmt(0),
                        style: theme.textTheme.labelSmall?.copyWith(
                          decoration: TextDecoration.lineThrough,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
                Text('/ ${product.unit}', style: theme.textTheme.labelSmall?.copyWith(fontSize: 12)),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: SizedBox(
                    height: 30,
                    width: 30,
                    child: FilledButton(
                      onPressed: soldOut ? null : onAdd,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(30, 30),
                        shape: const CircleBorder(),
                      ),
                      child: Icon(
                        qty > 0 ? Icons.add_rounded : Icons.add_rounded,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _tint(String seed) {
    List<Color> palette = <Color>[
      AppColors.accent,
      AppColors.primary,
      AppColors.warning,
      BrandMarks.photoLilac,
      BrandMarks.photoApricot,
    ];
    return palette[seed.hashCode.abs() % palette.length];
  }

  IconData _iconFor(String category) => switch (category) {
        'خضروات' => Icons.eco_rounded,
        'فواكه' => Icons.eco_rounded,
        'لحوم' => Icons.set_meal_rounded,
        'دواجن' => Icons.egg_rounded,
        _ => Icons.shopping_basket_rounded,
      };
}
