import '../domain/entities/kitchen_models.dart';

/// A kitchen data failure, carried as a stable code rather than a sentence.
///
/// The code is either the `error` the database function returned
/// (`dish_unavailable`, `below_min_order`, …) or a local one (`offline`,
/// `unauthorized`). The screen turns it into Arabic with `kitchenErrorText`, so
/// the same failure reads the same way on every surface and no Arabic string is
/// hard-coded in the data layer.
class KitchenException implements Exception {
  const KitchenException(this.code, {this.detail});

  final String code;
  final String? detail;

  @override
  String toString() => detail == null ? code : '$code ($detail)';
}

/// Data contract behind the kitchen list, one kitchen, the cart and checkout.
///
/// Two implementations: [DemoKitchenRepository] (in memory, seeded with three
/// kitchens in Faisal) and [SupabaseKitchenRepository] (`kitchen_cards`,
/// `kitchen_dishes`, `kitchen_orders` and the `place_kitchen_order` RPC from
/// migration 20270107).
abstract class KitchenRepository {
  /// Live kitchens, optionally narrowed to one area. `area == null` is every
  /// kitchen the operator has published.
  Future<List<Kitchen>> kitchens({String? area});

  /// `null` when the id does not exist or the kitchen is no longer published.
  Future<Kitchen?> kitchenById(String id);

  /// The kitchen's menu, ordered by section then `sort_order`.
  Future<List<KitchenDish>> dishes(String kitchenId);

  /// Sends the cook's application. Throws [KitchenException] with the backend's
  /// code when it refuses.
  Future<String> submitApplication(KitchenApplicationDraft draft);

  /// Creates the order and returns the stored row, with the server's receipt.
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft);

  /// The signed-in customer's kitchen orders, newest first.
  Future<List<KitchenOrder>> orders();

  /// One order, live. A missing or unreadable row emits `null`.
  Stream<KitchenOrder?> watchOrder(String id);

  /// Snapshot of one order, used by the polling fallback.
  Future<KitchenOrder?> orderById(String id);
}

/// Run before any submit so the demo and the backend reject the same input with
/// the same code instead of trusting the screen.
void validateKitchenDraft(KitchenOrderDraft draft) {
  if (draft.items.isEmpty) {
    throw const KitchenException('empty_cart');
  }
  if (draft.kitchenId.isEmpty) {
    throw const KitchenException('kitchen_not_found');
  }
  if (draft.address.details.trim().isEmpty) {
    throw const KitchenException('missing_address');
  }
  if (draft.paymentMethod.trim().isEmpty) {
    throw const KitchenException('invalid_payment_method');
  }
  for (final KitchenOrderItem item in draft.items) {
    if (item.qty <= 0) throw const KitchenException('invalid_qty');
  }
}
