import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_cart.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// Sizes and extras in the cart (20270215).
///
/// The cart used to be keyed by dish id, which meant two sizes of one dish could
/// not both be in it. These tests are that sentence, plus the two things that
/// break when a key changes: a choice made twice must not split a line, and a
/// cart saved before sizes existed must still restore.
void main() {
  KitchenDish dish({String id = 'd1', double price = 95, String unit = 'كيلو'}) => KitchenDish(
        id: id,
        kitchenId: 'k1',
        name: 'ملوخية',
        price: price,
        unit: unit,
      );

  const DishSize plate = DishSize(id: 's-plate', name: 'طبق', unit: 'طبق', price: 60);
  const DishSize kilo = DishSize(id: 's-kilo', name: 'كيلو', unit: 'كيلو', price: 95);
  const DishAddon pickles = DishAddon(id: 'a1', name: 'مخلل', price: 10);
  const DishAddon bread = DishAddon(id: 'a2', name: 'عيش', price: 5);

  test('two sizes of one dish are two lines', () {
    final KitchenCart cart = const KitchenCart()
        .add(dish(), size: plate)
        .add(dish(), size: kilo);

    expect(cart.lines.length, 2);
    expect(cart.qtyOf('d1'), 2, reason: 'the tile badge counts the dish across sizes');
    expect(cart.lineFor('d1', size: plate)?.unitPrice, 60);
    expect(cart.lineFor('d1', size: kilo)?.unitPrice, 95);
  });

  test('the same size twice is one line with a bigger quantity', () {
    final KitchenCart cart = const KitchenCart()
        .add(dish(), size: plate, qty: 1)
        .add(dish(), size: plate, qty: 2);
    expect(cart.lines.length, 1);
    expect(cart.lineFor('d1', size: plate)?.qty, 3);
  });

  test('the same size with different extras are different lines', () {
    final KitchenCart cart = const KitchenCart()
        .add(dish(), size: plate)
        .add(dish(), size: plate, addons: <DishAddon>[pickles]);
    expect(cart.lines.length, 2);
  });

  test('the order the extras were ticked in does not split a line', () {
    final KitchenCart cart = const KitchenCart()
        .add(dish(), size: plate, addons: <DishAddon>[pickles, bread])
        .add(dish(), size: plate, addons: <DishAddon>[bread, pickles]);
    expect(cart.lines.length, 1);
    expect(cart.lineFor('d1', size: plate, addons: <DishAddon>[pickles, bread])?.qty, 2);
  });

  test('the line total is the size price times the quantity, plus the extras once', () {
    final KitchenCart cart =
        const KitchenCart().add(dish(), size: plate, qty: 3, addons: <DishAddon>[pickles, bread]);
    final KitchenCartLine line = cart.items.single;
    expect(line.unitPrice, 60);
    expect(line.addonsTotal, 15);
    // 3 × 60 + 15, not 3 × 60 + 3 × 15.
    expect(line.total, 195);
    expect(cart.subtotal, 195);
  });

  test('the unit on the line is the size unit, not the dish unit', () {
    final KitchenCart cart = const KitchenCart().add(dish(unit: 'كيلو'), size: plate);
    expect(cart.items.single.unit, 'طبق',
        reason: 'a size name in the dish cell and the dish unit in the unit cell is the duplicate');
  });

  test('a dish with no size keeps the dish price and unit', () {
    final KitchenCart cart = const KitchenCart().add(dish());
    final KitchenCartLine line = cart.items.single;
    expect(line.unitPrice, 95);
    expect(line.unit, 'كيلو');
    expect(line.size, isNull);
  });

  test('a cart saved before sizes existed still restores', () {
    // Exactly what the previous version wrote: no size, no addons keys.
    const String saved = '{"kitchen_id":"k1","kitchen_name":"أم سلمى","lines":'
        '[{"dish":{"dish_id":"d1","kitchen_id":"k1","name":"ملوخية","price":95,"photo_url":null},'
        '"qty":2}]}';
    final KitchenCart? cart = KitchenCart.decode(saved);
    expect(cart, isNotNull);
    final KitchenCartLine line = cart!.items.single;
    expect(line.qty, 2);
    expect(line.unitPrice, 95);
    expect(line.size, isNull);
    expect(line.addons, isEmpty);
  });

  test('a sized line survives a cold start with its size and extras', () {
    final KitchenCart cart = const KitchenCart()
        .add(dish(), size: plate, qty: 2, addons: <DishAddon>[pickles])
        .named('أم سلمى');
    final KitchenCart? restored = KitchenCart.decode(cart.encode());
    final KitchenCartLine line = restored!.items.single;
    expect(line.size?.name, 'طبق');
    expect(line.size?.price, 60);
    expect(line.addons.single.name, 'مخلل');
    expect(line.total, 130);
  });
}
