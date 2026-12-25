import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/dish_filter.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// The customer's filter, and the one rule that decides whether it works: it
/// reads the same category and unit **values** the cook picks from, so a filter
/// cannot find nothing while the merchant sees options.
void main() {
  KitchenDish dish(String name, {String section = '', String unit = '', double price = 50}) =>
      KitchenDish(
        id: name,
        kitchenId: 'k1',
        name: name,
        price: price,
        section: section,
        unit: unit,
      );

  final List<KitchenDish> menu = <KitchenDish>[
    dish('كشري', section: 'أكل بيتي', unit: 'طبق', price: 60),
    dish('ملوخية', section: 'أكل بيتي', unit: 'كيلو', price: 80),
    dish('بامية', section: 'محاشي', unit: 'طبق', price: 45),
    dish('كيك', section: 'حلويات', unit: 'قطعة', price: 20),
  ];

  test('no filter passes everything', () {
    expect(const DishFilter().apply(menu).length, 4);
    expect(const DishFilter().isEmpty, isTrue);
  });

  test('the category is the section the cook picked from', () {
    final List<KitchenDish> sweet = const DishFilter(section: 'حلويات').apply(menu);
    expect(sweet.map((KitchenDish d) => d.name), <String>['كيك']);
  });

  test('the unit narrows inside the category', () {
    final List<KitchenDish> plates = const DishFilter(unit: 'طبق').apply(menu);
    expect(plates.map((KitchenDish d) => d.name), <String>['كشري', 'بامية']);
  });

  test('the price is a ceiling, not a range', () {
    final List<KitchenDish> cheap = const DishFilter(maxPrice: 50).apply(menu);
    expect(cheap.map((KitchenDish d) => d.name), <String>['بامية', 'كيك']);
    // The ceiling includes the value itself: «حتى ٥٠» means 50 too.
    expect(const DishFilter(maxPrice: 45).matches(menu[2]), isTrue);
  });

  test('the parts combine', () {
    final List<KitchenDish> home =
        const DishFilter(section: 'أكل بيتي', unit: 'كيلو').apply(menu);
    expect(home.map((KitchenDish d) => d.name), <String>['ملوخية']);
  });

  test('a dish with no unit is not hidden by a unit filter', () {
    // A row that predates the unit column. Hiding it would remove a dish from the
    // menu for a reason the customer cannot see.
    final KitchenDish old = dish('قديم', section: 'أكل بيتي');
    expect(const DishFilter(unit: 'كيلو').matches(old), isTrue);
  });

  test('the chips are built from the menu, never from a second list', () {
    expect(DishFilter.sectionsOf(menu),
        <String>['أكل بيتي', 'محاشي', 'حلويات']);
    expect(DishFilter.unitsOf(menu), <String>['طبق', 'كيلو', 'قطعة']);
  });
}
