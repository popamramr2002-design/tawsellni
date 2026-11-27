import '../../../../core/utils/json_utils.dart';

/// One grocery aisle, rendered as a chip at the top of `/grocery`.
///
/// Mirrors `grocery_categories` (migration 0035). `icon` is a Material icon
/// name; `groceryIcon` maps it with a safe fallback so an admin typo can never
/// break the list.
class GroceryCategory {
  const GroceryCategory({
    required this.id,
    required this.name,
    required this.slug,
    this.icon = 'shopping_basket',
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String slug;
  final String icon;
  final int sortOrder;

  factory GroceryCategory.fromMap(Map<String, dynamic> map) => GroceryCategory(
        id: Json.str(map['id']),
        name: Json.str(map['name_ar'], Json.str(map['name'])),
        slug: Json.str(map['slug']),
        icon: Json.str(map['icon'], 'shopping_basket'),
        sortOrder: Json.integer(map['sort_order']),
      );
}

/// A sellable grocery item. `stock` and `active` come straight from the admin
/// row: the UI uses [available] to disable the "+" button instead of guessing.
class GroceryProduct {
  const GroceryProduct({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.price,
    this.sku = '',
    this.description,
    this.imageUrl,
    this.unit = 'قطعة',
    this.stock = 0,
    this.active = true,
    this.categoryName = '',
  });

  final String id;
  final String categoryId;
  final String sku;
  final String name;
  final String? description;
  final String? imageUrl;
  final double price;
  final String unit;
  final int stock;
  final bool active;
  final String categoryName;

  bool get available => active && stock > 0;

  /// Buyable ceiling per line: never sell more than the shelf holds.
  int get maxQuantity => stock <= 0 ? 0 : (stock > 99 ? 99 : stock);

  factory GroceryProduct.fromMap(Map<String, dynamic> map) => GroceryProduct(
        id: Json.str(map['id']),
        categoryId: Json.str(map['category_id']),
        sku: Json.str(map['sku']),
        name: Json.str(map['name_ar'], Json.str(map['name'])),
        description: Json.strOrNull(map['description']),
        imageUrl: Json.strOrNull(map['image_url']),
        price: Json.dbl(map['price']),
        unit: Json.str(map['unit'], 'قطعة'),
        stock: Json.integer(map['stock']),
        active: Json.boolean(map['active'], true),
        categoryName: Json.str(Json.map(map['grocery_categories'])['name_ar']),
      );

  /// Includes `id` because the cart persists whole products in SharedPreferences
  /// (see [GroceryCart.encode]) and must rebuild them without a network call.
  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'category_id': categoryId,
        'sku': sku,
        'name_ar': name,
        'description': description,
        'image_url': imageUrl,
        'price': price,
        'unit': unit,
        'stock': stock,
        'active': active,
      };
}
