import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/grocery/domain/entities/cart_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/coupon_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';

GroceryProduct product({
  String id = 'p1',
  double price = 20,
  int stock = 10,
  bool active = true,
  String? name,
}) =>
    GroceryProduct(
      id: id,
      categoryId: 'c1',
      name: name ?? 'منتج $id',
      price: price,
      stock: stock,
      active: active,
    );

void main() {
  group('GroceryCart', () {
    test('add merges the quantity of the same product', () {
      final GroceryCart cart = const GroceryCart().add(product(), qty: 2).add(product());
      expect(cart.qtyOf('p1'), 3);
      expect(cart.itemCount, 3);
      expect(cart.lines.length, 1);
    });

    test('add never exceeds the shelf stock', () {
      final GroceryCart cart = const GroceryCart().add(product(stock: 2), qty: 5);
      expect(cart.qtyOf('p1'), 2);
    });

    test('add ignores an unavailable product', () {
      final GroceryCart cart = const GroceryCart().add(product(stock: 0));
      expect(cart.isEmpty, isTrue);
      expect(cart.add(product(active: false)).isEmpty, isTrue);
    });

    test('setQty(0) removes the line, setQty clamps to stock', () {
      final GroceryCart cart = const GroceryCart().add(product(stock: 4));
      expect(cart.setQty('p1', 99).qtyOf('p1'), 4);
      expect(cart.setQty('p1', 0).isEmpty, isTrue);
      expect(cart.setQty('missing', 3).qtyOf('p1'), 1);
    });

    test('subtotal and itemCount add every line', () {
      final GroceryCart cart = const GroceryCart()
          .add(product(id: 'a', price: 18.5), qty: 2)
          .add(product(id: 'b', price: 10), qty: 3);
      expect(cart.subtotal, closeTo(67, 0.001));
      expect(cart.itemCount, 5);
    });

    test('encode/decode round-trips the whole cart', () {
      final GroceryCart cart = const GroceryCart().add(product(name: 'طماطم'), qty: 2);
      final GroceryCart? restored = GroceryCart.decode(cart.encode());
      expect(restored, isNotNull);
      expect(restored!.qtyOf('p1'), 2);
      expect(restored.items.single.product.name, 'طماطم');
    });

    test('decode survives corrupt or foreign payloads', () {
      expect(GroceryCart.decode('not json'), isNull);
      expect(GroceryCart.decode('{"a":1}'), isNull);
      // One unreadable line is dropped instead of discarding the whole cart.
      final GroceryCart? restored = GroceryCart.decode(
        '[{"qty":"x"},'
        '{"product":{"id":"p1","name_ar":"طماطم","price":20,"stock":3,"active":true},'
        '"qty":2}]',
      );
      expect(restored, isNotNull);
      expect(restored!.qtyOf('p1'), 2);
      expect(GroceryCart.decode('[{"qty":"x"}]')!.isEmpty, isTrue);
    });
  });

  group('GroceryTotals', () {
    test('adds delivery and service on top of the discounted subtotal', () {
      const GroceryTotals totals = GroceryTotals(
        subtotal: 100,
        discount: 10,
      );
      expect(totals.payableSubtotal, 90);
      expect(totals.total, 90 + groceryDeliveryFee + groceryServiceFee);
    });

    test('never discounts below zero or above the subtotal', () {
      expect(GroceryTotals.of(const GroceryCart(), discount: 50).discount, 0);
      // No delivery or service fee before something is in the cart.
      expect(GroceryTotals.of(const GroceryCart()).isEmpty, isTrue);
      expect(GroceryTotals.of(const GroceryCart()).total, 0);
      final GroceryCart cart = const GroceryCart().add(product(price: 30));
      expect(GroceryTotals.of(cart, discount: 90).discount, 30);
      expect(GroceryTotals.of(cart, discount: 90).payableSubtotal, 0);
    });
  });

  group('Coupon', () {
    test('percent and flat amounts stack and clamp to the subtotal', () {
      const Coupon coupon = Coupon(code: 'X', percentOff: 10, amountOff: 25, minSubtotal: 100);
      expect(coupon.discountFor(200), closeTo(45, 0.001));
      expect(coupon.discountFor(40), 0);
      expect(const Coupon(code: 'Y', amountOff: 500).discountFor(80), 80);
    });

    test('rejection explains the minimum order and disabled codes', () {
      const Coupon coupon = Coupon(code: 'X', minSubtotal: 150);
      expect(coupon.rejection(100), contains('150'));
      expect(coupon.rejection(160), isNull);
      expect(const Coupon(code: 'Z', active: false).rejection(999), isNotNull);
    });
  });
}
