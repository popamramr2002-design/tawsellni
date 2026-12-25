import 'entities/kitchen_models.dart';

/// What a customer narrows the menu by: a category, a unit, and a price ceiling.
///
/// **The rows are the admin's, not a vocabulary of their own.** The category here
/// is `kitchen_dishes.section`, whose values are the `dish_sections` rows the cook
/// picks from in her editor and the admin owns; the unit is `dish_units`, the same
/// rows. A filter that carries its own list of names finds nothing the moment the
/// two lists drift, which is why this holds the *value* and never a second copy of
/// the options.
///
/// Price is a ceiling and not a range: «حتى ٥٠» is the question a customer asks.
class DishFilter {
  const DishFilter({this.section, this.unit, this.maxPrice});

  /// The category, exactly as `dish_sections.name` spells it. Null is "all".
  final String? section;

  /// The unit, exactly as `dish_units.name` spells it. Null is "all".
  final String? unit;

  /// The most a single dish may cost, in pounds. Null is "no ceiling".
  final double? maxPrice;

  bool get isEmpty => section == null && unit == null && maxPrice == null;

  DishFilter withSection(String? value) =>
      DishFilter(unit: unit, maxPrice: maxPrice, section: value);

  DishFilter withUnit(String? value) =>
      DishFilter(section: section, maxPrice: maxPrice, unit: value);

  DishFilter withMaxPrice(double? value) =>
      DishFilter(section: section, unit: unit, maxPrice: value);

  /// Whether [dish] passes every part of the filter that is set.
  ///
  /// A dish whose unit is empty is not hidden by a unit filter — it is a row that
  /// predates the unit column, and hiding it would quietly remove a dish from the
  /// menu for a reason the customer cannot see.
  bool matches(KitchenDish dish) {
    if (section != null && dish.section != section) return false;
    if (unit != null && dish.unit.trim().isNotEmpty && dish.unit != unit) {
      return false;
    }
    if (maxPrice != null && dish.price > maxPrice!) return false;
    return true;
  }

  List<KitchenDish> apply(Iterable<KitchenDish> dishes) =>
      dishes.where(matches).toList(growable: false);

  /// The categories present in [dishes], in the order the admin sorted them.
  ///
  /// Built from the dishes rather than from the whole `dish_sections` list: a chip
  /// that filters to nothing is a dead end, and the customer's menu is the only
  /// place these chips appear.
  static List<String> sectionsOf(Iterable<KitchenDish> dishes) {
    final Set<String> seen = <String>{};
    for (final KitchenDish dish in dishes) {
      if (dish.section.trim().isNotEmpty) seen.add(dish.section);
    }
    return seen.toList(growable: false);
  }

  /// The units present in [dishes], the same way.
  static List<String> unitsOf(Iterable<KitchenDish> dishes) {
    final Set<String> seen = <String>{};
    for (final KitchenDish dish in dishes) {
      if (dish.unit.trim().isNotEmpty) seen.add(dish.unit);
    }
    return seen.toList(growable: false);
  }

  /// The kitchens a customer still sees once the four parts of the filter are set.
  ///
  /// The four are his, in his order: **القسم، الوحدة، السعر، المطبخ**. The first
  /// three narrow the dishes; the fourth narrows the kitchens by name. A kitchen
  /// with nothing left after the dish filters is not shown, because a card whose
  /// menu is empty under this filter is a dead end the customer has to tap to
  /// discover.
  ///
  /// [query] is matched against the kitchen's name and area, case- and
  /// whitespace-insensitively, and an empty query matches every kitchen.
  static List<Kitchen> kitchensFor(
    Iterable<Kitchen> kitchens,
    Map<String, List<KitchenDish>> menus,
    DishFilter filter, {
    String query = '',
  }) {
    final String needle = query.trim();
    final List<Kitchen> out = <Kitchen>[];
    for (final Kitchen kitchen in kitchens) {
      if (needle.isNotEmpty &&
          !kitchen.name.contains(needle) &&
          !kitchen.area.contains(needle)) {
        continue;
      }
      final List<KitchenDish> menu = menus[kitchen.id] ?? const <KitchenDish>[];
      // No filter on the dishes: every kitchen that passes the name stays.
      if (filter.section == null &&
          filter.unit == null &&
          filter.maxPrice == null) {
        out.add(kitchen);
        continue;
      }
      if (filter.apply(menu).isNotEmpty) out.add(kitchen);
    }
    return out;
  }
}
