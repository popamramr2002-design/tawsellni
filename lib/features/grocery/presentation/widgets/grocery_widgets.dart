import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/format/numbers.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/entities/product_model.dart';

/// `42 ج.م` — whole pounds keep no decimals; anything with piastres keeps two.
String groceryMoney(double value) =>
    Numbers.money(value, compact: value == value.roundToDouble());

/// Maps the admin-editable icon name to a Material icon with a safe fallback.
IconData groceryIcon(String name) => switch (name) {
      'eco' => Icons.eco_rounded,
      'egg' => Icons.egg_rounded,
      'bakery_dining' => Icons.bakery_dining_rounded,
      'local_drink' => Icons.local_drink_rounded,
      'cleaning_services' => Icons.cleaning_services_rounded,
      'rice_bowl' => Icons.rice_bowl_rounded,
      _ => Icons.shopping_basket_rounded,
    };

/// Product image with a branded placeholder: the demo catalogue has no photos,
/// and a broken URL must never leave an empty grey box.
class GroceryImage extends StatelessWidget {
  const GroceryImage({
    super.key,
    this.url,
    this.height = 90,
    this.icon,
    this.label,
  });

  final String? url;
  final double height;
  final IconData? icon;

  /// The product name, when this image stands for one. Without it every tile
  /// in the catalogue drew the same basket on the same gradient, so twelve
  /// different products read as twelve copies of one thing. The first letter is
  /// the only fact the placeholder has, so it is the only thing it shows.
  final String? label;

  @override
  Widget build(BuildContext context) {
    // No explicit width: the placeholder fills whatever the parent allows (a
    // grid cell, a hero area) and stays bounded inside a Row such as the cart
    // line, which wraps it in a SizedBox.
    final Widget placeholder = Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[AppColors.primarySoft, AppColors.surfaceMuted],
        ),
        borderRadius: AppRadius.mdAll,
      ),
      child: label != null && label!.trim().isNotEmpty
          // The initial fills the tile by scaling the step, not by inventing a
          // size: a font size computed from a layout box is the type scale
          // leaking into a widget.
          ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                String.fromCharCode(label!.trim().runes.first),
                style: AppTextStyles.h1(AppColors.primary),
              ),
            )
          : Icon(icon ?? Icons.shopping_basket_rounded,
              size: height * 0.42, color: AppColors.primary),
    );
    final String? source = url;
    if (source == null || source.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: AppRadius.mdAll,
      child: Image.network(
        source,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      ),
    );
  }
}

/// One tile of the two-column catalogue grid.
class GroceryProductCard extends StatelessWidget {
  const GroceryProductCard({
    super.key,
    required this.product,
    required this.onTap,
    required this.onAdd,
  });

  final GroceryProduct product;
  final VoidCallback onTap;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('grocery-product-${product.id}'),
      padding: const EdgeInsets.all(AppSpacing.s8),
      onTap: onTap,
      semanticLabel: '${product.name}، ${groceryMoney(product.price)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GroceryImage(url: product.imageUrl, height: 88, label: product.name),
          AppSpacing.h8,
          Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body13(),
          ),
          const Spacer(),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  groceryMoney(product.price),
                  style: AppTextStyles.h4(AppColors.textPrimary),
                ),
              ),
              Semantics(
                button: true,
                enabled: onAdd != null,
                label: 'أضف ${product.name} للسلة',
                child: InkWell(
                  key: ValueKey<String>('grocery-add-${product.id}'),
                  borderRadius: AppRadius.smAll,
                  onTap: onAdd,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: onAdd == null ? AppColors.surfaceMuted : AppColors.secondary,
                      borderRadius: AppRadius.smAll,
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: onAdd == null ? AppColors.textTertiary : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// `label … value` row used by both money summaries.
class GrocerySummaryRow extends StatelessWidget {
  const GrocerySummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.valueKey,
    this.highlight = false,
    this.negative = false,
    this.infoKey,
    this.infoText,
  });

  final String label;
  final String value;
  final String? valueKey;
  final bool highlight;
  final bool negative;

  /// An ⓘ beside the label that explains the number in a dialog.
  ///
  /// A fee a person cannot ask about is a fee they assume is padding, and the
  /// delivery fee is the one number on this screen that changes with the address
  /// he picks.
  final String? infoKey;
  final String? infoText;

  @override
  Widget build(BuildContext context) {
    final Color color = negative
        ? AppColors.success
        : highlight
            ? AppColors.textPrimary
            : AppColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: <Widget>[
          Flexible(
            child: Text(
              label,
              style: highlight
                  ? AppTextStyles.h4(color)
                  : AppTextStyles.body13(AppColors.textSecondary),
            ),
          ),
          if (infoText != null) ...<Widget>[
            SizedBox(width: AppSpacing.s4),
            InkResponse(
              key: infoKey == null ? null : ValueKey<String>(infoKey!),
              onTap: () => showDialog<void>(
                context: context,
                builder: (BuildContext context) => AlertDialog(
                  title: Text(infoText!.isEmpty ? '' : label),
                  content: Text(infoText!),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(MaterialLocalizations.of(context).okButtonLabel),
                    ),
                  ],
                ),
              ),
              radius: 16,
              child: Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const Spacer(),
          Text(
            value,
            key: valueKey == null ? null : ValueKey<String>(valueKey!),
            style: highlight ? AppTextStyles.h3(color) : AppTextStyles.body13(color),
          ),
        ],
      ),
    );
  }
}
