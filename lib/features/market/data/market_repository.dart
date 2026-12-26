import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../domain/entities/market_models.dart';

class MarketRepository {
  MarketRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _marketCategoryColumns =
      'id, name, slug, icon, sort_order';
  static const String _marketProductColumns =
      'id, category_id, name, price, image_url, description, unit, discount, stock, active, market_categories(name)';
  static const String _marketOrderColumns =
      'id, user_id, subtotal, delivery_fee, total, request_id, status, created_at, promo_code, discount_amount, reference';
  static const String _marketOrderItemColumns =
      'id, product_id, name_snapshot, qty, unit_price';

  sb.SupabaseClient get _db {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  Future<List<MarketCategory>> categories() async {
    if (_demo) {
      return List<MarketCategory>.of(DemoStore.instance.categories)
        ..sort((MarketCategory a, MarketCategory b) => a.sortOrder.compareTo(b.sortOrder));
    }
    final List<dynamic> rows =
        await _db.from('market_categories').select(_marketCategoryColumns).eq('active', true).order('sort_order');
    return rows.map((dynamic row) => MarketCategory.fromMap(Json.map(row))).toList();
  }

  Future<List<MarketProduct>> products({String? categoryId, String query = ''}) async {
    if (_demo) {
      final String q = query.trim();
      return DemoStore.instance.products.where((MarketProduct p) {
        final bool inCategory = categoryId == null || p.categoryId == categoryId;
        final bool matches = q.isEmpty || p.name.contains(q);
        return inCategory && matches;
      }).toList();
    }
    var builder = _db.from('market_products').select(_marketProductColumns).eq('active', true);
    if (categoryId != null) builder = builder.eq('category_id', categoryId);
    final List<dynamic> rows = await builder.order('name');
    final String q = query.trim();
    return rows
        .map((dynamic row) => MarketProduct.fromMap(Json.map(row)))
        .where((MarketProduct p) => q.isEmpty || p.name.contains(q))
        .toList();
  }

  /// Returns the discount amount for a promo code, or throws with a readable reason.
  Future<double> validatePromo(String code, double subtotal) async {
    if (code.trim().isEmpty) return 0;
    if (_demo) {
      if (code.trim().toUpperCase() != 'TAWSEL10') {
        throw const AppException('الكود غير صحيح', code: 'promo_invalid');
      }
      if (subtotal < 100) {
        throw const AppException('الحد الأدنى للطلب 100 ج.م', code: 'promo_min');
      }
      return (subtotal * 0.10 * 100).roundToDouble() / 100;
    }
    final dynamic result = await _db.rpc('validate_promo', params: <String, dynamic>{
      'p_code': code.trim(),
      'p_subtotal': subtotal,
      'p_service': 'grocery',
    });
    final Map<String, dynamic> row = result is List && result.isNotEmpty
        ? Json.map(result.first)
        : const <String, dynamic>{};
    if (!Json.boolean(row['valid'])) {
      throw AppException(Json.str(row['reason'], 'الكود غير صالح'), code: 'promo_invalid');
    }
    return Json.dbl(row['discount']);
  }

  Future<MarketOrder> placeOrder({
    required MarketCart cart,
    required String address,
    required GeoPoint point,
    double deliveryFee = 15,
    String? promoCode,
    double discount = 0,
  }) async {
    if (cart.isEmpty) throw const AppException('السلة فاضية', code: 'EMPTY_CART');
    if (_demo) {
      return DemoStore.instance.placeMarketOrder(
        cart: cart,
        address: address,
        point: point,
        deliveryFee: deliveryFee,
        promoCode: promoCode,
        discount: discount,
      );
    }
    try {
      final dynamic result = await _db.rpc('place_market_order', params: <String, dynamic>{
        'p_address': address,
        'p_lat': point.lat,
        'p_lng': point.lng,
        'p_delivery_fee': deliveryFee,
        'p_promo': promoCode,
        'p_items': cart.items
            .map((CartLine line) => <String, dynamic>{
                  'product_id': line.product.id,
                  'qty': line.qty,
                })
            .toList(),
      });
      final MarketOrder order = MarketOrder.fromMap(Json.map(result));
      return MarketOrder(
        id: order.id,
        userId: order.userId,
        subtotal: order.subtotal,
        deliveryFee: order.deliveryFee,
        total: order.total,
        requestId: order.requestId,
        status: order.status,
        items: cart.items
            .map((CartLine line) => MarketOrderItem(
                  id: line.product.id,
                  productId: line.product.id,
                  name: line.product.name,
                  qty: line.qty,
                  unitPrice: line.product.finalPrice,
                ))
            .toList(),
        createdAt: order.createdAt ?? DateTime.now(),
        promoCode: promoCode,
        discountAmount: order.discountAmount,
      );
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  Future<List<MarketOrder>> myOrders() async {
    if (_demo) {
      return DemoStore.instance.marketOrders
          .where((MarketOrder o) => o.userId == _userId)
          .toList();
    }
    final List<dynamic> rows = await _db
        .from('market_orders')
        .select('$_marketOrderColumns, market_order_items($_marketOrderItemColumns)')
        .eq('user_id', _userId ?? '')
        .order('created_at', ascending: false);
    return rows.map((dynamic row) => MarketOrder.fromMap(Json.map(row))).toList();
  }
}
