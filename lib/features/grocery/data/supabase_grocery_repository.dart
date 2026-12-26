import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cache/app_cache.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/coupon_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../domain/entities/product_model.dart';
import 'grocery_repository.dart';
import '../../../core/network/realtime.dart';

/// The real grocery backend: `grocery_categories`, `grocery_products` and
/// `grocery_orders` (migration 0035).
///
/// Every read is scoped to active rows, and every write is a row the RLS
/// policies already allow (`user_id = auth.uid()`). A deployment that stopped
/// before 0035 has no grocery tables, so failures surface as a readable
/// [GroceryException] and the screen shows its error state instead of crashing.
///
/// ⚠️ Hooks only: nothing here has run against the project yet — the
/// `grocery_enabled` flag stays `false` until Phase 12 (DEBT-015).
class SupabaseGroceryRepository implements GroceryRepository {
  SupabaseGroceryRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String? userId;

  /// The aisle join every product read needs, so the three queries that build a
  /// [GroceryProduct] cannot drift apart.
  static const String _productColumns =
      'id, category_id, sku, name_ar, description, image_url, price, unit, '
      'stock, active';
  static const String _productSelect =
      '$_productColumns, grocery_categories(name_ar)';

  /// Explicit column lists (DEBT-042) — shared const per table.
  ///
  /// `name` is not one of them. `grocery_categories` has `name_ar` (migration
  /// 0035) and never had a plain `name`: this list was copied from
  /// `market_categories`, which does. Asking for a column that does not exist
  /// fails the whole request with 42703, so the aisle list answered
  /// «تعذّر تحميل أقسام السوبر ماركت» on every open, for every user, while the
  /// products underneath loaded fine.
  static const String _groceryCategoryColumns =
      'id, slug, name_ar, icon, sort_order';
  static const String _groceryOrderColumns =
      'id, user_id, status, total, items, address, payment_method, created_at, '
      'slot_label, notes, reference';

  @override
  Future<List<GroceryCategory>> categories() async {
    final Object? cached = AppCache.groceryProducts.get('categories');
    if (cached is List<GroceryCategory>) return cached;
    try {
      final List<dynamic> rows = await client
          .from('grocery_categories')
          .select(_groceryCategoryColumns)
          .eq('active', true)
          .order('sort_order');
      final List<GroceryCategory> result = rows
          .map((dynamic row) => GroceryCategory.fromMap(Json.map(row)))
          .toList();
      AppCache.groceryProducts.set('categories', result);
      return result;
    } catch (_) {
      throw const GroceryException('تعذّر تحميل أقسام السوبر ماركت.');
    }
  }

  @override
  Future<List<GroceryProduct>> products({String? categoryId}) async {
    final String cacheKey = categoryId ?? 'all';
    final Object? cached = AppCache.groceryProducts.get(cacheKey);
    if (cached is List<GroceryProduct>) return cached;
    try {
      PostgrestFilterBuilder<List<Map<String, dynamic>>> query = client
          .from('grocery_products')
          .select(_productSelect)
          .eq('active', true);
      if (categoryId != null) query = query.eq('category_id', categoryId);
      final List<Map<String, dynamic>> rows = await query.order('name_ar');
      final List<GroceryProduct> result =
          rows.map(GroceryProduct.fromMap).toList();
      AppCache.groceryProducts.set(cacheKey, result);
      return result;
    } catch (_) {
      throw const GroceryException('تعذّر تحميل المنتجات.');
    }
  }

  @override
  Future<List<GroceryProduct>> search(String query) async {
    final String needle = query.trim();
    if (needle.isEmpty) return products();
    try {
      final String safe = needle.replaceAll(RegExp(r'[,()%]'), ' ').trim();
      final List<Map<String, dynamic>> rows = await client
          .from('grocery_products')
          .select(_productSelect)
          .eq('active', true)
          .or('name_ar.ilike.%$safe%,description.ilike.%$safe%')
          .order('name_ar');
      return rows.map(GroceryProduct.fromMap).toList();
    } catch (_) {
      throw const GroceryException('تعذّر تنفيذ البحث.');
    }
  }

  @override
  Future<GroceryProduct?> productById(String id) async {
    try {
      final Map<String, dynamic>? row = await client
          .from('grocery_products')
          .select(_productSelect)
          .eq('id', id)
          .eq('active', true)
          .maybeSingle();
      return row == null ? null : GroceryProduct.fromMap(row);
    } catch (_) {
      throw const GroceryException('تعذّر تحميل المنتج.');
    }
  }

  /// Server-side validation (DEBT-017): `validate_promo` owns the rules, so a
  /// code the admin created, expired or capped is judged by the database, not by
  /// a list shipped in the app. It also counts `grocery_orders` for
  /// `usage_limit` and rejects codes whose `applicable_to` excludes grocery.
  @override
  Future<Coupon> validateCoupon(
    String code, {
    required double subtotal,
    String service = 'grocery',
  }) async {
    try {
      // `p_service` was sent before this too, but `validate_promo` had no such
      // parameter and PostgREST drops a body key the function does not take:
      // every code was judged as a grocery code, silently. The parameter is
      // added in supabase/drafts and this call is what uses it.
      final dynamic result =
          await client.rpc('validate_promo', params: <String, dynamic>{
        'p_code': code.trim(),
        'p_subtotal': subtotal,
        'p_service': service,
      });
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : const <String, dynamic>{};
      if (!Json.boolean(row['valid'])) {
        throw GroceryException(Json.str(row['reason'], 'الكود غير صحيح'));
      }
      return Coupon.quoted(
        code: Json.str(row['code'], code.trim().toUpperCase()),
        discount: Json.dbl(row['discount']),
      );
    } on GroceryException {
      rethrow;
    } catch (_) {
      throw const GroceryException('تعذّر التحقق من الكود، حاول مرة أخرى.');
    }
  }

  @override
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft) async {
    validateDraft(draft);
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      throw const GroceryException('سجّل الدخول لإتمام الطلب.');
    }
    try {
      final dynamic result =
          await client.rpc('place_grocery_order', params: <String, dynamic>{
        'p_items': draft.items
            .map((GroceryOrderItem item) => <String, dynamic>{
                  'product_id': item.productId,
                  'name': item.name,
                  'qty': item.qty,
                  'unit_price': item.unitPrice,
                })
            .toList(),
        'p_address': draft.address.toMap(),
        'p_payment_method': draft.paymentMethod,
        'p_delivery_slot': draft.slotLabel ?? 'الآن',
        'p_coupon_code': draft.couponCode,
        'p_idempotency_key': draft.idempotencyKey,
        'p_scheduled_at': draft.scheduledAt?.toUtc().toIso8601String(),
        'p_notes': draft.notes,
      });
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      if (row.containsKey('error')) {
        throw GroceryException(Json.str(row['reason'],
            Json.str(row['error'], 'تعذّر إتمام الطلب. حاول مرة أخرى.')));
      }
      if (row.containsKey('valid') && !Json.boolean(row['valid'])) {
        throw GroceryException(Json.str(row['reason'], 'الكود غير صحيح'));
      }
      return GroceryOrder(
        id: Json.str(row['order_id']),
        userId: uid,
        status: GroceryOrderStatus.pending,
        total: Json.dbl(row['total']),
        items: draft.items,
        address: draft.address,
        paymentMethod: draft.paymentMethod,
        createdAt: DateTime.now(),
        slotLabel: draft.slotLabel,
        notes: draft.notes,
      );
    } catch (error) {
      if (error is GroceryException) rethrow;
      throw const GroceryException('تعذّر إتمام الطلب. حاول مرة أخرى.');
    }
  }

  @override
  Stream<GroceryOrder?> watchOrder(String id) {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      return Stream<GroceryOrder?>.error(
          const GroceryException('سجّل الدخول لعرض طلبك.'));
    }
    return client
        .from('grocery_orders')
        .stream(primaryKey: <String>['id'])
        .eq('id', id)
        .eq('user_id', uid)
        .keepOnChannelFailure()
        .map((List<Map<String, dynamic>> rows) =>
            rows.isEmpty ? null : GroceryOrder.fromMap(rows.first));
  }

  @override
  Future<GroceryOrder?> orderById(String id) async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      throw const GroceryException('سجّل الدخول لعرض طلبك.');
    }
    try {
      final Map<String, dynamic>? row = await client
          .from('grocery_orders')
          .select(_groceryOrderColumns)
          .eq('id', id)
          .eq('user_id', uid)
          .maybeSingle();
      return row == null ? null : GroceryOrder.fromMap(row);
    } catch (_) {
      throw const GroceryException('تعذّر تحميل الطلب.');
    }
  }

  @override
  Future<List<GroceryOrder>> orders() async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      throw const GroceryException('سجّل الدخول لعرض طلباتك.');
    }
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('grocery_orders')
          .select(_groceryOrderColumns)
          .eq('user_id', uid)
          .order('created_at', ascending: false);
      return rows.map(GroceryOrder.fromMap).toList();
    } catch (_) {
      throw const GroceryException('تعذّر تحميل طلباتك.');
    }
  }
}
