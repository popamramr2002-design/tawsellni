import 'kitchen_models.dart';

/// What the customer narrowed the browse to: a category, a unit, a price
/// ceiling, a kitchen — any combination of them.
///
/// It is one object rather than four booleans on the screen because the chips,
/// the result count and the empty state all have to agree about what is active,
/// and three copies of that state is how a screen ends up saying «لا نتائج» while
/// a chip is still lit.
///
/// Filtering happens on the dishes, not on the kitchens: «محشي تحت ١٠٠» is a
/// question about a dish, and a kitchen survives it only because one of its
/// dishes does. That is also why the card shows the matching dishes rather than
/// the whole menu — the answer to the question, not the shop around it.
class KitchenBrowseFilter {
  const KitchenBrowseFilter({
    this.categories = const <String>{},
    this.units = const <String>{},
    this.maxPrice,
    this.kitchenId,
    this.onlyToday = false,
  });

  /// Empty means every category, not none.
  final Set<String> categories;

  /// Empty means every unit.
  final Set<String> units;

  /// The ceiling, inclusive. Null means any price.
  final double? maxPrice;

  /// One kitchen, or null for all of them.
  final String? kitchenId;

  /// «أصناف النهارده»: only what she cooked today (20270216).
  final bool onlyToday;

  bool get isEmpty =>
      categories.isEmpty &&
      units.isEmpty &&
      maxPrice == null &&
      kitchenId == null &&
      !onlyToday;

  int get activeCount =>
      (categories.isEmpty ? 0 : 1) +
      (units.isEmpty ? 0 : 1) +
      (maxPrice == null ? 0 : 1) +
      (kitchenId == null ? 0 : 1) +
      (onlyToday ? 1 : 0);

  bool matches(KitchenDish dish) {
    if (onlyToday && !dish.isToday) return false;
    if (categories.isNotEmpty && !categories.contains(dish.section)) return false;
    if (units.isNotEmpty && !units.contains(dish.unit)) return false;
    if (maxPrice != null && dish.price > maxPrice!) return false;
    return true;
  }

  /// The dishes of one kitchen that survive the filter.
  List<KitchenDish> apply(List<KitchenDish> dishes) =>
      dishes.where(matches).toList(growable: false);

  KitchenBrowseFilter copyWith({
    Set<String>? categories,
    Set<String>? units,
    double? maxPrice,
    String? kitchenId,
    bool? onlyToday,
    bool clearMaxPrice = false,
    bool clearKitchen = false,
  }) =>
      KitchenBrowseFilter(
        categories: categories ?? this.categories,
        units: units ?? this.units,
        maxPrice: clearMaxPrice ? null : (maxPrice ?? this.maxPrice),
        kitchenId: clearKitchen ? null : (kitchenId ?? this.kitchenId),
        onlyToday: onlyToday ?? this.onlyToday,
      );

  @override
  bool operator ==(Object other) =>
      other is KitchenBrowseFilter &&
      other.maxPrice == maxPrice &&
      other.kitchenId == kitchenId &&
      other.onlyToday == onlyToday &&
      _sameSet(other.categories, categories) &&
      _sameSet(other.units, units);

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(categories),
        Object.hashAllUnordered(units),
        maxPrice,
        kitchenId,
        onlyToday,
      );

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}
