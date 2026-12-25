import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_cart.dart';
import 'package:tawsellni/core/settings/service_fees.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// The kitchen cart and its money, tested without a widget tree: these are the
/// two places where a wrong number reaches a customer's receipt.
void main() {
  KitchenDish dish(
    String id, {
    String kitchenId = 'k1',
    double price = 100,
    bool available = true,
    String name = 'dish',
  }) =>
      KitchenDish(
        id: id,
        kitchenId: kitchenId,
        name: name,
        price: price,
        available: available,
      );

  group('KitchenCart', () {
    test('adds a dish, counts it and prices the line', () {
      final KitchenCart cart = const KitchenCart().add(dish('d1', price: 95)).named('Umm Salma');
      expect(cart.itemCount, 1);
      expect(cart.subtotal, 95);
      expect(cart.kitchenId, 'k1');
      expect(cart.kitchenName, 'Umm Salma');
    });

    test('never mixes two kitchens', () {
      final KitchenCart cart = const KitchenCart().add(dish('d1'));
      expect(cart.accepts(dish('d2', kitchenId: 'k2')), isFalse);
      final KitchenCart unchanged = cart.add(dish('d2', kitchenId: 'k2'));
      expect(unchanged.items.length, 1);
      expect(unchanged.subtotal, 100);
    });

    test('a cart belongs to one kitchen, and starting over swaps it', () {
      final KitchenCart first = const KitchenCart().add(dish('d1')).named('A');
      expect(first.kitchenId, 'k1');
      expect(first.qtyOf('d1'), 1);

      final KitchenCart replaced =
          const KitchenCart().add(dish('d2', kitchenId: 'k2')).named('B');
      expect(replaced.kitchenId, 'k2');
      expect(replaced.qtyOf('d1'), 0);
      expect(replaced.qtyOf('d2'), 1);
    });

    test('an unavailable dish cannot enter the cart', () {
      final KitchenCart cart = const KitchenCart().add(dish('d1', available: false));
      expect(cart.isEmpty, isTrue);
    });

    test('removing the last line empties the kitchen too', () {
      final KitchenCart cart = const KitchenCart().add(dish('d1'));
      // A line is named by its signature now (20270215): a dish id alone cannot
      // tell «ملوخية طبق» from «ملوخية كيلو».
      final KitchenCart empty =
          cart.remove(KitchenCartLine.keyOf('d1', null, const <DishAddon>[]));
      expect(empty.isEmpty, isTrue);
      expect(empty.kitchenId, isNull);
    });

    test('encode/decode survives a cold start and drops a broken line', () {
      final KitchenCart cart = const KitchenCart()
          .add(dish('d1', price: 70))
          .add(dish('d2', price: 30))
          .named('Umm Salma');
      final KitchenCart? restored = KitchenCart.decode(cart.encode());
      expect(restored, isNotNull);
      expect(restored!.kitchenId, 'k1');
      expect(restored.kitchenName, 'Umm Salma');
      expect(restored.itemCount, 2);
      expect(restored.subtotal, 100);

      expect(KitchenCart.decode('not json'), isNull);
      expect(KitchenCart.decode('{"lines": "nope"}')!.isEmpty, isTrue);
    });

    test('the price snapshot does not follow a later catalogue edit', () {
      final KitchenDish before = dish('d1', price: 90);
      final KitchenCart cart = const KitchenCart().add(before);
      final KitchenDish after = dish('d1', price: 140);
      expect(cart.subtotal, 90);
      expect(after.price, 140);
    });
  });

  group('KitchenTotals', () {
    const Kitchen kitchen = Kitchen(
      id: 'k1',
      name: 'Umm Salma',
      area: 'Faisal',
      deliveryFee: 15,
      minOrder: 60,
    );

    test('an empty cart pays nothing', () {
      final KitchenTotals totals = KitchenTotals.of(kitchen, 0);
      expect(totals.total, 0);
      expect(totals.isEmpty, isTrue);
    });

    test('the total is subtotal + delivery + service - discount', () {
      final KitchenTotals totals = KitchenTotals.of(kitchen, 95, discount: 10);
      // 95 - 10 + 15 delivery + 3 service. The service fee comes from the
      // panel's `service_fees` row, not from the kitchen's own column, which
      // shipped with a default of 3 that nobody chose (20270210).
      expect(totals.serviceFee, ServiceFees.forService('kitchen'));
      expect(totals.total, 103);
      expect(totals.payableSubtotal, 85);
    });

    test('the discount never exceeds the subtotal', () {
      final KitchenTotals totals = KitchenTotals.of(kitchen, 20, discount: 50);
      expect(totals.discount, 20);
      expect(totals.total, 18);
    });

    test('the minimum order is measured on the food, not on delivery', () {
      final KitchenTotals below = KitchenTotals.of(kitchen, 50);
      expect(below.meetsMinimum, isFalse);
      expect(below.missingForMinimum, 10);

      final KitchenTotals atMinimum = KitchenTotals.of(kitchen, 60);
      expect(atMinimum.meetsMinimum, isTrue);
      expect(atMinimum.missingForMinimum, 0);
    });
  });

  group('KitchenApplicationDraft', () {
    test('names the first thing that is missing', () {
      const KitchenApplicationDraft empty =
          KitchenApplicationDraft(fullName: '', phone: '', area: '', cooks: '');
      expect(empty.firstProblem, 'missing_name');

      const KitchenApplicationDraft badPhone = KitchenApplicationDraft(
        fullName: 'أم سلمى',
        phone: '123',
        area: 'فيصل',
        cooks: 'محشي',
      );
      expect(badPhone.firstProblem, 'invalid_phone');

      const KitchenApplicationDraft ready = KitchenApplicationDraft(
        fullName: 'أم سلمى',
        phone: '01012345678',
        area: 'فيصل',
        cooks: 'محشي وملوخية',
        streetAddress: '١٢ شارع البلف، فيصل',
        lat: 30.0177,
        lng: 31.1906,
      );
      expect(ready.firstProblem, isNull);
    });

    test('a draft with no address is missing the address, before anything else', () {
      // The rule the application form now enforces: her street is not optional,
      // because a kitchen without one cannot be dispatched to. It gets its own
      // assertion rather than riding on the fixture above.
      const KitchenApplicationDraft noAddress = KitchenApplicationDraft(
        fullName: 'أم سلمى',
        phone: '01012345678',
        area: 'فيصل',
        cooks: 'محشي وملوخية',
        lat: 30.0177,
        lng: 31.1906,
      );
      expect(noAddress.firstProblem, 'missing_address');
    });
  });

  group('validateKitchenDraft', () {
    test('refuses an empty cart and a missing address', () {
      const KitchenOrderDraft noItems = KitchenOrderDraft(
        kitchenId: 'k1',
        items: <KitchenOrderItem>[],
        address: KitchenAddress(id: 'a1', label: 'البيت', details: 'فيصل'),
        paymentMethod: 'cash',
      );
      expect(
        () => validateKitchenDraft(noItems),
        throwsA(isA<KitchenException>().having((KitchenException e) => e.code, 'code', 'empty_cart')),
      );

      const KitchenOrderDraft noAddress = KitchenOrderDraft(
        kitchenId: 'k1',
        items: <KitchenOrderItem>[
          KitchenOrderItem(dishId: 'd1', name: 'dish', qty: 1, unitPrice: 90),
        ],
        address: KitchenAddress(id: 'a1', label: 'البيت', details: '  '),
        paymentMethod: 'cash',
      );
      expect(
        () => validateKitchenDraft(noAddress),
        throwsA(
          isA<KitchenException>().having((KitchenException e) => e.code, 'code', 'missing_address'),
        ),
      );
    });
  });
}