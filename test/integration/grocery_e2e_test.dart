@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/features/grocery/data/supabase_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/coupon_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';

import 'support/live_backend.dart';

/// G2 / DEBT-015 — the grocery journey the rider actually walks, against the
/// live backend instead of in-memory factories:
///
///   1. `/grocery` loads real products;
///   2. three of them go into a cart;
///   3. the subtotal comes from those catalogue prices;
///   4. `TAWSEL10` is accepted for that subtotal;
///   5. `/checkout` places the order (one idempotency key, one row);
///   6. `/grocery/order/:id` reads the order back, priced by the server.
///
/// Steps 7–8 (the admin moves the status, the rider sees it live) are covered
/// separately: the widget tests in `test/grocery_order_tracking_test.dart` assert
/// the timeline and the delivered state, and 0050's server receipt is proven in
/// `grocery_repository_integration_test.dart`. What is left here is the part a
/// unit test cannot show — that the three steps agree with each other on real
/// rows.
void main() {
  final bool live = liveEnabled;
  late SupabaseGroceryRepository repository;

  const GroceryAddress address = GroceryAddress(
    id: 'addr-e2e',
    label: 'البيت',
    details: '١٢ شارع ٩، المعادي، القاهرة',
  );
  const String coupon = 'TAWSEL10';
  const double deliveryFee = 15;
  const double serviceFee = 3;

  setUpAll(() async {
    if (!live) return;
    final User user = await signInTestUser(riderEmail);
    repository = SupabaseGroceryRepository(
      client: Supabase.instance.client,
      userId: user.id,
    );
  });

  tearDownAll(() async {
    if (live) await signOutTestUser();
  });

  test(
    'catalogue → cart → coupon → checkout → tracking read-back',
    () async {
      // 1. `/grocery`
      final List<GroceryProduct> catalog = await repository.products();
      expect(catalog.length, greaterThanOrEqualTo(3));
      // Three different aisles' worth of shopping, deliberately above
      // `TAWSEL10`'s 100 EGP minimum (the coupon below would be rejected
      // otherwise, which is a different test).
      final List<GroceryProduct> picked = (List<GroceryProduct>.of(catalog)
            ..sort((GroceryProduct a, GroceryProduct b) => b.price.compareTo(a.price)))
          .take(3)
          .toList(growable: false);

      // 2 + 3. the cart, priced only from the catalogue it is showing
      final List<GroceryOrderItem> items = <GroceryOrderItem>[
        for (final GroceryProduct product in picked)
          GroceryOrderItem(
            productId: product.id,
            name: product.name,
            qty: 2,
            unitPrice: product.price,
          ),
      ];
      final double subtotal = items.fold<double>(
        0,
        (double sum, GroceryOrderItem item) => sum + item.total,
      );
      expect(subtotal, greaterThanOrEqualTo(100));

      // 4. the coupon, decided by the server
      final Coupon applied = await repository.validateCoupon(coupon, subtotal: subtotal);
      expect(applied.code, coupon.toUpperCase());
      // The amount is the server's answer for *this* subtotal, not a local rule.
      final double discount = applied.discountFor(subtotal);
      expect(discount, greaterThan(0));

      // 5. `/checkout`
      final GroceryOrder placed = await repository.placeOrder(
        GroceryOrderDraft(
          items: items,
          subtotal: subtotal,
          deliveryFee: deliveryFee,
          serviceFee: serviceFee,
          discount: discount,
          total: subtotal + deliveryFee + serviceFee - discount,
          address: address,
          paymentMethod: 'cash',
          couponCode: coupon,
          slotLabel: '١٢ م — ٤ م',
          notes: 'integration e2e',
          idempotencyKey: 'e2e-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      expect(placed.id, isNotEmpty);
      expect(placed.status, GroceryOrderStatus.pending);
      expect(placed.items, hasLength(3));

      // 6. `/grocery/order/:id`
      final GroceryOrder? tracked = await repository.orderById(placed.id);
      expect(tracked, isNotNull);
      expect(tracked!.id, placed.id);
      expect(tracked.items, hasLength(3));
      expect(tracked.address.details, address.details);
      // The receipt on screen is the stored one, not the cart's arithmetic: the
      // total the server wrote (0050) survives the read-back, to the pound.
      expect(tracked.total, closeTo(placed.total, 0.01));
      expect(
        tracked.total,
        closeTo(subtotal + deliveryFee + serviceFee - discount, 0.01),
      );
    },
    skip: live ? null : liveSkip,
  );

  test(
    'the live order stream emits the stored order (the tracking screen source)',
    () async {
      final List<GroceryProduct> catalog = await repository.products();
      final GroceryProduct product = catalog.first;
      final double subtotal = product.price;
      final GroceryOrder placed = await repository.placeOrder(
        GroceryOrderDraft(
          items: <GroceryOrderItem>[
            GroceryOrderItem(
              productId: product.id,
              name: product.name,
              qty: 1,
              unitPrice: product.price,
            ),
          ],
          subtotal: subtotal,
          deliveryFee: deliveryFee,
          serviceFee: serviceFee,
          discount: 0,
          total: subtotal + deliveryFee + serviceFee,
          address: address,
          paymentMethod: 'cash',
          slotLabel: '٤ م — ٨ م',
          idempotencyKey: 'e2e-stream-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );

      final GroceryOrder? first = await repository.watchOrder(placed.id).first.timeout(
            const Duration(seconds: 15),
            onTimeout: () => null,
          );
      expect(first, isNotNull);
      expect(first!.id, placed.id);
      expect(first.status, GroceryOrderStatus.pending);
    },
    skip: live ? null : liveSkip,
  );
}
