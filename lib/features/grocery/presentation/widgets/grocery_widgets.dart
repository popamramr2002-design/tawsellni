import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/format/numbers.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/entities/product_model.dart';
import '../../../../core/format/numbers.dart';

/// `42 ج.م` — whole pounds keep no decimals; anything with piastres keeps two.
String groceryMoney(double value) =>
    Numbers.money(value, compact: value == value.roundToDouble());

/// «10 ج.م / كيلو» — the price and what it buys, on one line.
///
/// A shopper scans for the number, and the unit next to it answers the question
/// the number raises. It used to be a row of its own, which cost the grid a whole
/// line per card and told nobody anything a glance could not.
String groceryPriceWithUnit(GroceryProduct product) {
  final String unit = product.unit.trim();
  // No currency word on the card: «ج.م 14 / كيلو» is wider than a third of the
  // screen and the unit was being cut to «كي…». The number and what it buys fit;
  // the currency is stated on the cart, the product page and the total, and it
  // is in the card's semantic label.
  final String price = Numbers.money(
    product.price,
    withCurrency: false,
    compact: product.price == product.price.roundToDouble(),
  );
  return unit.isEmpty ? price : '$price / $unit';
}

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
        // While the picture is on its way the tile shows the same letter it
        // would fall back to. Without this the tile is an empty white box for
        // the length of the request, which on a slow connection is the first
        // thing a customer sees of the market.
        loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) =>
            progress == null ? child : placeholder,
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
    // A shelf is browsed, not admired. At 390 the card is about 110 wide and
    // three fit across, so the whole grid is visible without scrolling past two
    // items that cost ten pounds each: the picture is an aid to recognition at
    // 108, the name is two lines at the body size, and the price sits beside its
    // unit on one line because «10 ج.م / كيلو» is what a shopper scans for.
    return AppCard(
      key: ValueKey<String>('grocery-product-${product.id}'),
      padding: const EdgeInsets.all(AppSpacing.s6),
      radius: AppRadius.mdAll,
      onTap: onTap,
      semanticLabel: '${product.name}، ${groceryMoney(product.price)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          GroceryImage(url: product.imageUrl, height: 108, label: product.name),
          AppSpacing.h6,
          Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body13(),
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                // Scale down rather than clip: at 360 three cards leave 104
                // points each and «18.50 / كيلو» was cut to «18.50 /…». A price
                // that shrinks is still a price; one that is cut is a mystery.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    groceryPriceWithUnit(product),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // No inline weight: the type scale owns it, and the price is
                    // already the darkest ink on the card.
                    style: AppTextStyles.body13().copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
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
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: onAdd == null
                          ? AppColors.surfaceMuted
                          : AppColors.secondary,
                      borderRadius: AppRadius.smAll,
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      size: 16,
                      color:
                          onAdd == null ? AppColors.textTertiary : Colors.white,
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
  });

  final String label;
  final String value;
  final String? valueKey;
  final bool highlight;
  final bool negative;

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
          Text(
            label,
            style: highlight
                ? AppTextStyles.h4(color)
                : AppTextStyles.body13(AppColors.textSecondary),
          ),
          const Spacer(),
          Text(
            value,
            key: valueKey == null ? null : ValueKey<String>(valueKey!),
            style: highlight
                ? AppTextStyles.h3(color)
                : AppTextStyles.body13(color),
          ),
        ],
      ),
    );
  }
}
