import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// The receipt's unit column, from the data side (20270211).
///
/// Three things have to hold or the column prints a lie: the dish carries the
/// admin's unit, the draft refuses an available dish without one the way the row
/// does, and a stored order line keeps the unit it was placed with.
void main() {
  group('the dish carries the unit the admin owns', () {
    test('read from the row', () {
      final KitchenDish dish = KitchenDish.fromMap(<String, dynamic>{
        'id': 'd1',
        'kitchen_id': 'k1',
        'name': 'ملوخية',
        'price': 50,
        'unit': 'كيلو',
      });
      expect(dish.unit, 'كيلو');
    });

    test('an older row without one reads as empty, not as a guess', () {
      final KitchenDish dish = KitchenDish.fromMap(<String, dynamic>{
        'id': 'd1',
        'kitchen_id': 'k1',
        'name': 'ملوخية',
        'price': 50,
      });
      expect(dish.unit, '');
    });

    test('the draft refuses an available dish with no unit', () {
      const KitchenDishDraft draft = KitchenDishDraft(
        kitchenId: 'k1',
        name: 'ملوخية',
        price: 50,
        section: 'أكل بيتي جاهز',
      );
      expect(draft.firstProblem, 'missing_unit');

      expect(draft.copyWith(unit: 'طبق').firstProblem, isNull);
    });

    test('an unavailable dish may sit without one', () {
      const KitchenDishDraft draft = KitchenDishDraft(
        kitchenId: 'k1',
        name: 'ملوخية',
        price: 50,
        available: false,
        section: 'أكل بيتي جاهز',
      );
      expect(draft.firstProblem, isNull);
    });

    test('the unit is always written, empty included', () {
      // No default on the column any more (20270211): leaving the key out would
      // hand the insert to a fallback that no longer exists, so the draft always
      // sends the field the form validated.
      const KitchenDishDraft draft = KitchenDishDraft(
          kitchenId: 'k1', name: 'ملوخية', price: 50, section: 'أكل بيتي جاهز');
      expect(draft.toMap()['unit'], '');

      expect(draft.copyWith(unit: 'كيلو').toMap()['unit'], 'كيلو');
    });

    test('editing a dish keeps the unit it already had', () {
      final KitchenDish dish = KitchenDish.fromMap(<String, dynamic>{
        'id': 'd1',
        'kitchen_id': 'k1',
        'name': 'ملوخية',
        'price': 50,
        'unit': 'صينية',
        'section': 'أكل بيتي جاهز',
      });
      expect(KitchenDishDraft.fromDish(dish).unit, 'صينية');
    });
  });

  group('a dish has a category, because the row says so', () {
    test('a draft with no category is refused with its own code', () {
      const KitchenDishDraft draft = KitchenDishDraft(
        kitchenId: 'k1',
        name: 'ملوخية',
        price: 50,
        unit: 'كيلو',
      );
      expect(draft.firstProblem, 'missing_section');
    });

    test('the category is carried into the write', () {
      const KitchenDishDraft draft = KitchenDishDraft(
        kitchenId: 'k1',
        name: 'ملوخية',
        price: 50,
        unit: 'كيلو',
        section: 'محشي وورق عنب',
      );
      expect(draft.firstProblem, isNull);
      expect(draft.toMap()['section'], 'محشي وورق عنب');
    });
  });

  group('the line freezes the unit it was placed with', () {
    test('read from the stored line', () {
      final KitchenOrderItem item = KitchenOrderItem.fromMap(<String, dynamic>{
        'dish_id': 'd1',
        'name': 'ملوخية',
        'qty': 2,
        'price': 50,
        'unit': 'كيلو',
      });
      expect(item.unit, 'كيلو');
      expect(item.total, 100);
    });

    test('a line written before the freeze reads as empty', () {
      final KitchenOrderItem item = KitchenOrderItem.fromMap(<String, dynamic>{
        'dish_id': 'd1',
        'name': 'ملوخية',
        'qty': 1,
        'price': 50,
      });
      expect(item.unit, '');
    });

    test('round-trips through the cart snapshot', () {
      const KitchenOrderItem item = KitchenOrderItem(
        dishId: 'd1',
        name: 'ملوخية',
        qty: 1,
        unitPrice: 50,
        unit: 'طبق',
      );
      expect(KitchenOrderItem.fromMap(item.toMap()).unit, 'طبق');
    });
  });
}
