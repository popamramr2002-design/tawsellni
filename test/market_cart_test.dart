import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/market/domain/entities/market_models.dart';

void main() {
  const MarketProduct tomato = MarketProduct(
    id: 'p1',
    categoryId: 'veg',
    name: 'طماطم',
    price: 12.5,
    unit: 'كيلو',
    stock: 40,
  );
  const MarketProduct discounted = MarketProduct(
    id: 'p2',
    categoryId: 'veg',
    name: 'خيار',
    price: 20,
    unit: 'كيلو',
    discount: 10,
    stock: 10,
  );

  group('MarketProduct', () {
    test('applies percentage discount', () {
      expect(discounted.finalPrice, 18);
      expect(tomato.finalPrice, 12.5);
    });

    test('is unavailable when out of stock or inactive', () {
      expect(tomato.available, isTrue);
      expect(
        const MarketProduct(id: 'x', categoryId: 'c', name: 'لحمة', price: 200, stock: 0).available,
        isFalse,
      );
      expect(
        const MarketProduct(id: 'y', categoryId: 'c', name: 'شاي', price: 50, stock: 5, active: false)
            .available,
        isFalse,
      );
    });
  });

  group('MarketCart', () {
    test('starts empty', () {
      const MarketCart cart = MarketCart();
      expect(cart.isEmpty, isTrue);
      expect(cart.count, 0);
      expect(cart.subtotal, 0);
    });

    test('adding the same product increments its quantity', () {
      final MarketCart cart = const MarketCart().add(tomato).add(tomato);
      expect(cart.count, 2);
      expect(cart.lines.length, 1);
      expect(cart.subtotal, 25);
    });

    test('setQty(0) removes the line', () {
      final MarketCart cart = const MarketCart().add(tomato).add(discounted);
      expect(cart.subtotal, 30.5);
      final MarketCart updated = cart.setQty('p1', 0);
      expect(updated.lines.containsKey('p1'), isFalse);
      expect(updated.subtotal, 18);
    });

    test('subtotal uses discounted prices', () {
      final MarketCart cart = const MarketCart().add(discounted, qty: 3);
      expect(cart.subtotal, 54);
      expect(cart.count, 3);
    });

    test('clear empties everything', () {
      final MarketCart cart = const MarketCart().add(tomato).clear();
      expect(cart.isEmpty, isTrue);
    });
  });
}
