@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/features/grocery/data/grocery_repository.dart';
import 'package:tawsellni/features/grocery/data/supabase_grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/coupon_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';

import 'support/live_backend.dart';

/// D5 — catalogue → order → order read-back on `grocery_orders` (DEBT-015).
/// Written, never run here.
void main() {
  final bool live = liveEnabled;
  late SupabaseGroceryRepository repository;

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
    'list products → place an order → read it back',
    () async {
      final List<GroceryProduct> products = await repository.products();
      expect(products, isNotEmpty);
      final GroceryProduct product = products.first;

      final double subtotal = product.price;
      const double deliveryFee = 15;
      const double serviceFee = 3;
      const GroceryOrderDraft draft = GroceryOrderDraft(
        items: <GroceryOrderItem>[],
        subtotal: 0,
        deliveryFee: deliveryFee,
        serviceFee: serviceFee,
        discount: 0,
        total: 0,
        address: GroceryAddress(
          id: 'integration',
          label: 'اختبار',
          details: '١٢ شارع ٩، المعادي، القاهرة',
        ),
        paymentMethod: 'cash',
        slotLabel: 'في نفس اليوم',
      );
      final GroceryOrderDraft filled = GroceryOrderDraft(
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
        address: draft.address,
        paymentMethod: draft.paymentMethod,
        slotLabel: draft.slotLabel,
      );

      final GroceryOrder created = await repository.placeOrder(filled);
      expect(created.id, isNotEmpty);
      expect(created.status, GroceryOrderStatus.pending);
      expect(created.items.single.productId, product.id);

      // ⚠️ No cleanup row delete: `grocery_orders` deletes are admin-only in the
      // RLS policies, so the run leaves one order on the rider-test account.
      final GroceryOrder? read = await repository.orderById(created.id);
      expect(read, isNotNull);
      expect(read!.id, created.id);
      expect(read.items.single.name, product.name);
      expect(read.address.details, draft.address.details);
    },
    skip: live ? false : liveSkip,
  );

  // DEBT-017: the discount now comes from `validate_promo` (expiry, minimum,
  // `applicable_to`, `usage_limit` live in the database), not from the app's
  // `localPromoCodes` list. Read-only: validating a code writes nothing.
  test(
    'a coupon is validated by the backend, case-insensitively',
    () async {
      final Coupon applied = await repository.validateCoupon('tawsel10', subtotal: 200);
      expect(applied.code, 'TAWSEL10');
      expect(applied.discountFor(200), closeTo(20, 0.01));

      try {
        await repository.validateCoupon('TAWSEL10', subtotal: 50);
        fail('a code below its minimum order must be rejected');
      } on GroceryException catch (error) {
        expect(error.message, contains('100'));
      }

      try {
        await repository.validateCoupon('NOPE', subtotal: 200);
        fail('an unknown code must be rejected');
      } on GroceryException catch (error) {
        expect(error.message, contains('غير صحيح'));
      }
    },
    skip: live ? false : liveSkip,
  );

  // DEBT-017 (G1): the whole receipt now comes from `place_grocery_order`.
  GroceryOrderDraft draftFor(GroceryProduct product,
      {int qty = 3, double fakePrice = 0.01, String? coupon, String? key}) {
    return GroceryOrderDraft(
      items: <GroceryOrderItem>[
        GroceryOrderItem(productId: product.id, name: product.name, qty: qty, unitPrice: fakePrice),
      ],
      subtotal: qty * fakePrice,
      deliveryFee: 15,
      serviceFee: 3,
      discount: 0,
      total: qty * fakePrice + 18,
      address: const GroceryAddress(id: 'integration', label: 'اختبار', details: '١٢ شارع ٩، المعادي'),
      paymentMethod: 'cash',
      slotLabel: 'الآن',
      couponCode: coupon,
      idempotencyKey: key,
    );
  }

  test(
    'one idempotency key places exactly one order',
    () async {
      final GroceryProduct product = (await repository.products()).first;
      final String key = 'it-${DateTime.now().microsecondsSinceEpoch}';
      final int before = (await repository.orders()).length;
      final GroceryOrder first = await repository.placeOrder(draftFor(product, key: key));
      final GroceryOrder second = await repository.placeOrder(draftFor(product, key: key));
      expect(second.id, first.id);
      expect((await repository.orders()).length, before + 1);
    },
    skip: live ? false : liveSkip,
  );

  test(
    'an invalid coupon is rejected by the server, not by the app',
    () async {
      final GroceryProduct product = (await repository.products()).first;
      await expectLater(
        repository.placeOrder(draftFor(product, coupon: 'NOPE')),
        throwsA(isA<GroceryException>()),
      );
    },
    skip: live ? false : liveSkip,
  );

  test(
    'the receipt is priced from the database even when the client lies',
    () async {
      final GroceryProduct product = (await repository.products()).first;
      // The draft claims 0.01 per unit; the server must use the real price.
      final GroceryOrder order = await repository.placeOrder(draftFor(product, fakePrice: 0.01));
      expect(order.total, closeTo(product.price * 3 + 15 + 3, 0.01));
    },
    skip: live ? false : liveSkip,
  );

  test(
    'the user only sees their own orders',
    () async {
      final List<GroceryOrder> mine = await repository.orders();
      final String? userId = Supabase.instance.client.auth.currentUser?.id;
      for (final GroceryOrder order in mine) {
        expect(order.userId, userId);
      }
    },
    skip: live ? false : liveSkip,
  );
}
