import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// The owner's rule, tested with his own numbers.
///
/// «اختيار صنفين صنف مدتة ٤٠ دقيقة وصنف مدة ٥٠ دقيقة اذن مدة تحضير الاوردر ٥٠
/// دقيقة» — the order takes as long as its slowest dish. Not the sum (90), not
/// the average (45).
void main() {
  KitchenDishDraft dish({String name = 'طبق', int? prep}) => KitchenDishDraft(
        kitchenId: 'k1',
        name: name,
        unit: 'طبق',
        section: 'أطباق',
        price: 60,
        prepMinutes: prep,
      );

  test('two dishes of 40 and 50 make an order of 50', () {
    expect(orderPrepMinutes(<int?>[40, 50]), 50);
    expect(orderPrepMinutes(<int?>[50, 40]), 50);
  });

  test('one dish is its own time', () {
    expect(orderPrepMinutes(<int?>[35]), 35);
  });

  test('the longest arriving last moves the estimate', () {
    // The order exists with one dish; the cook adds a slower one afterwards. The
    // estimate is computed from the dishes, so it moves without anybody editing
    // a second number.
    expect(orderPrepMinutes(<int?>[40]), 40);
    expect(orderPrepMinutes(<int?>[40, 30]), 40);
    expect(orderPrepMinutes(<int?>[40, 30, 50]), 50);
  });

  test('a dish with no time makes the estimate unknown, not zero', () {
    // Zero would read as «instant» and pull the order down to 40. The honest
    // answer is that nobody knows yet.
    expect(orderPrepMinutes(<int?>[40, null]), isNull);
    expect(orderPrepMinutes(<int?>[null]), isNull);
    expect(orderPrepMinutes(<int?>[0, 40]), isNull);
  });

  test('no dishes means no estimate', () {
    expect(orderPrepMinutes(const <int?>[]), isNull);
  });

  test('a dish cannot be saved without a time', () {
    // The same refusal the unit gets, for the same reason: the value would have
    // to be invented at the order, and an invented duration is a promise.
    expect(dish(name: 'ملوخية', prep: null).firstProblem, 'missing_prep');
    expect(dish(name: 'ملوخية', prep: 0).firstProblem, 'missing_prep');
    expect(dish(name: 'ملوخية', prep: 40).firstProblem, isNull);
  });

  test('the time reaches the row it is saved with', () {
    expect(dish(prep: 40).toMap()['prep_minutes'], 40);
    expect(dish(prep: null).toMap()['prep_minutes'], isNull);
  });
}
