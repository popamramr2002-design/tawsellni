@Tags(<String>['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tawsellni/features/grocery/data/supabase_grocery_repository.dart';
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
