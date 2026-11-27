import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cache/app_cache.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/coupon_model.dart';
import '../domain/entities/grocery_order_model.dart';
import '../domain/entities/product_model.dart';
import 'grocery_repository.dart';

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
  static const String _productSelect = '*, grocery_categories(name_ar)';

  @override
  Future<List<GroceryCategory>> categories() async {
    final Object? cached = AppCache.groceryProducts.get('categories');
    if (cached is List<GroceryCategory>) return cached;
    try {
      final List<dynamic> rows = await client
          .from('grocery_categories')
          .select()
          .eq('active', true)
          .order('sort_order');
      final List<GroceryCategory> result =
          rows.map((dynamic row) => GroceryCategory.fromMap(Json.map(row))).toList();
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
      PostgrestFilterBuilder<List<Map<String, dynamic>>> query =
          client.from('grocery_products').select(_productSelect).eq('active', true);
      if (categoryId != null) query = query.eq('category_id', categoryId);
      final List<Map<String, dynamic>> rows = await query.order('name_ar');
      final List<GroceryProduct> result = rows.map(GroceryProduct.fromMap).toList();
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

  /// Local list on purpose (DEBT-017): checkout must not depend on a promo
  /// table read, and [localPromoCodes] keeps both modes identical.
  @override
  Future<Coupon?> coupon(String code) async {
    final String needle = code.trim().toUpperCase();
    for (final Coupon coupon in localPromoCodes) {
      if (coupon.code == needle) return coupon;
    }
    return null;
  }

  @override
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft) async {
    validateDraft(draft);
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      throw const GroceryException('سجّل الدخول لإتمام الطلب.');
    }
    try {
      final Map<String, dynamic> row = await client
          .from('grocery_orders')
          .insert(<String, dynamic>{
            ...draft.toMap(),
            'user_id': uid,
          })
          .select()
          .single();
      return GroceryOrder.fromMap(row);
    } catch (_) {
      throw const GroceryException('تعذّر إتمام الطلب. حاول مرة أخرى.');
    }
  }

  @override
  Stream<GroceryOrder?> watchOrder(String id) {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      return Stream<GroceryOrder?>.error(const GroceryException('سجّل الدخول لعرض طلبك.'));
    }
    return client
        .from('grocery_orders')
        .stream(primaryKey: <String>['id'])
        .eq('id', id)
        .eq('user_id', uid)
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
          .select()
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
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: false);
      return rows.map(GroceryOrder.fromMap).toList();
    } catch (_) {
      throw const GroceryException('تعذّر تحميل طلباتك.');
    }
  }
}
