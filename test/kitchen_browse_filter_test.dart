import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_filter.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// The customer's filter: category, unit, price and kitchen, combinable.
///
/// «محشي تحت ١٠٠ جنيه من مطبخ قريب» is the sentence this has to answer, so the
/// tests are written as that sentence: each part narrows, and the parts together
/// narrow further rather than replacing one another.
void main() {
  KitchenDish dish({
    required String id,
    required String name,
    required String section,
    required String unit,
    required double price,
    String kitchenId = 'k1',
  }) =>
      KitchenDish(
        id: id,
        kitchenId: kitchenId,
        name: name,
        section: section,
        unit: unit,
        price: price,
      );

  final KitchenDish mahshiKilo = dish(
      id: 'd1', name: 'محشي', section: 'محشي وورق عنب', unit: 'كيلو', price: 95);
  final KitchenDish mahshiPlate = dish(
      id: 'd2', name: 'محشي طبق', section: 'محشي وورق عنب', unit: 'طبق', price: 140);
  final KitchenDish molokhia = dish(
      id: 'd3', name: 'ملوخية', section: 'أكل بيتي جاهز', unit: 'كيلو', price: 70);
  final KitchenDish otherKitchen = dish(
      id: 'd4',
      name: 'محشي تاني',
      section: 'محشي وورق عنب',
      unit: 'كيلو',
      price: 80,
      kitchenId: 'k2');

  final List<KitchenDish> menu = <KitchenDish>[
    mahshiKilo,
    mahshiPlate,
    molokhia,
    otherKitchen,
  ];

  test('an empty filter keeps the whole menu and says it is empty', () {
    const KitchenBrowseFilter filter = KitchenBrowseFilter();
    expect(filter.isEmpty, isTrue);
    expect(filter.activeCount, 0);
    expect(filter.apply(menu).length, 4);
  });

  test('a category narrows, and an empty set means every category', () {
    const KitchenBrowseFilter filter =
        KitchenBrowseFilter(categories: <String>{'محشي وورق عنب'});
    expect(filter.apply(menu).map((KitchenDish d) => d.id), <String>['d1', 'd2', 'd4']);
  });

  test('the price ceiling is inclusive, because «تحت ١٠٠» includes ٩٥', () {
    const KitchenBrowseFilter filter = KitchenBrowseFilter(maxPrice: 95);
    expect(filter.apply(menu).map((KitchenDish d) => d.id), <String>['d1', 'd3', 'd4']);
  });

  test('the sentence from the brief: mahshi, under 100, one unit', () {
    const KitchenBrowseFilter filter = KitchenBrowseFilter(
      categories: <String>{'محشي وورق عنب'},
      maxPrice: 100,
      units: <String>{'كيلو'},
    );
    // Both kitchens' kilo mahshi survive; the 140 plate does not.
    expect(filter.apply(menu).map((KitchenDish d) => d.id), <String>['d1', 'd4']);
    expect(filter.activeCount, 3);
  });

  test('two categories are a union, not an intersection', () {
    const KitchenBrowseFilter filter = KitchenBrowseFilter(
      categories: <String>{'محشي وورق عنب', 'أكل بيتي جاهز'},
    );
    expect(filter.apply(menu).length, 4);
  });

  test('the kitchen id is the screen\'s job, not the dish\'s', () {
    // `matches` answers about a dish; which kitchens are shown is decided by the
    // screen, because a kitchen with no matching dish must disappear entirely.
    const KitchenBrowseFilter filter = KitchenBrowseFilter(kitchenId: 'k2');
    expect(filter.isEmpty, isFalse);
    expect(filter.apply(menu).length, 4);
  });

  test('clearing one part leaves the others', () {
    const KitchenBrowseFilter filter = KitchenBrowseFilter(
      categories: <String>{'سمك'},
      maxPrice: 200,
    );
    final KitchenBrowseFilter cleared = filter.copyWith(clearMaxPrice: true);
    expect(cleared.maxPrice, isNull);
    expect(cleared.categories, <String>{'سمك'});
  });

  test('today only keeps what she cooked today, and combines with the rest', () {
    final KitchenDish todaysMahshi = dish(
        id: 'd5', name: 'محشي النهارده', section: 'محشي وورق عنب', unit: 'كيلو', price: 90);
    final KitchenDish today = KitchenDish(
      id: todaysMahshi.id,
      kitchenId: todaysMahshi.kitchenId,
      name: todaysMahshi.name,
      section: todaysMahshi.section,
      unit: todaysMahshi.unit,
      price: todaysMahshi.price,
      isToday: true,
    );

    const KitchenBrowseFilter todayOnly = KitchenBrowseFilter(onlyToday: true);
    expect(todayOnly.matches(today), isTrue);
    expect(todayOnly.matches(mahshiKilo), isFalse);
    expect(todayOnly.isEmpty, isFalse);

    const KitchenBrowseFilter todayAndCheap =
        KitchenBrowseFilter(onlyToday: true, maxPrice: 95);
    expect(todayAndCheap.apply(<KitchenDish>[today, mahshiKilo]), <KitchenDish>[today]);
  });

  test('two filters that mean the same thing are equal', () {
    // The provider is compared by value: a rebuilt but identical filter must not
    // rebuild the list.
    const KitchenBrowseFilter a = KitchenBrowseFilter(
      categories: <String>{'سمك', 'محشي وورق عنب'},
      units: <String>{'كيلو'},
      maxPrice: 100,
    );
    const KitchenBrowseFilter b = KitchenBrowseFilter(
      categories: <String>{'محشي وورق عنب', 'سمك'},
      units: <String>{'كيلو'},
      maxPrice: 100,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
