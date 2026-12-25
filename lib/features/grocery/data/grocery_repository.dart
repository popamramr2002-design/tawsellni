import '../domain/entities/coupon_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../domain/entities/product_model.dart';

/// Raised for any grocery data failure the UI should show as an error state.
class GroceryException implements Exception {
  const GroceryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Data contract behind `/grocery`, `/cart` and `/checkout`.
///
/// Two implementations: [DemoGroceryRepository] (in memory, seeded) and
/// [SupabaseGroceryRepository] (`grocery_categories`, `grocery_products` and
/// `grocery_orders` from migration 0035).
abstract class GroceryRepository {
  /// Aisles for the chip row, already sorted by `sort_order`.
  Future<List<GroceryCategory>> categories();

  /// Active products, optionally narrowed to one aisle.
  Future<List<GroceryProduct>> products({String? categoryId});

  /// Active products whose name or description contains [query].
  Future<List<GroceryProduct>> search(String query);

  /// `null` when the id does not exist (or the product is no longer active).
  Future<GroceryProduct?> productById(String id);

  /// Checks [code] against the backend's own rules for [subtotal] and returns
  /// the discount it allowed (DEBT-017). Throws [GroceryException] carrying the
  /// backend's Arabic reason when the code is unknown, expired, below its
  /// minimum, not meant for grocery, or out of uses.
  /// [service] is what the code is being spent on — 'grocery' or 'kitchen'.
  /// A promo scoped to one service must not pay for another, and the database
  /// cannot judge that from a code and a subtotal alone.
  Future<Coupon> validateCoupon(
    String code, {
    required double subtotal,
    String service = 'grocery',
  });

  /// Creates the order and returns the stored row (with its real id).
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft);

  /// The signed-in user's grocery orders, newest first.
  Future<List<GroceryOrder>> orders();

  /// One order, live: the stored row first and again on every change
  /// (`grocery_orders` is in the `supabase_realtime` publication). A missing or
  /// unreadable row emits `null` so the screen can show its empty state.
  Stream<GroceryOrder?> watchOrder(String id);

  /// Snapshot of one order, used by the 3-second polling fallback. `null` when
  /// the order does not exist (or belongs to another user).
  Future<GroceryOrder?> orderById(String id);
}

/// Run by both repositories so demo and backend reject the same input with the
/// same message instead of trusting the screen.
void validateDraft(GroceryOrderDraft draft) {
  if (draft.items.isEmpty) {
    throw const GroceryException('السلة فارغة، أضف منتجًا أولًا.');
  }
  if (draft.address.details.trim().isEmpty) {
    throw const GroceryException('اختر عنوان التوصيل.');
  }
  if (draft.paymentMethod.trim().isEmpty) {
    throw const GroceryException('اختر طريقة الدفع.');
  }
  final double computed = draft.items.fold<double>(
    0,
    (double sum, GroceryOrderItem item) => sum + item.total,
  );
  if ((computed - draft.subtotal).abs() > 0.01) {
    throw const GroceryException('إجمالي الطلب غير متطابق، أعد تحميل السلة.');
  }
}
