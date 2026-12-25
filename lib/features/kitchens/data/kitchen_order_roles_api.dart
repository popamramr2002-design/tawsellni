import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/observability/app_logger.dart';
import '../domain/entities/kitchen_order_roles.dart';

/// The two server reads behind the split order screen.
///
/// Neither half of an order can be assembled on the device: `kitchens.phone` is
/// outside every client role's column grant (20270159), `kitchen_orders` has no
/// policy for a captain, and `requests` has none for a cook. So each half comes
/// from a function that checks who is asking — `kitchen_order_handover` for a
/// member of that kitchen, `kitchen_delivery_view` for the captain the delivery
/// is assigned to — and this class is the only place that calls them.
///
/// Both reads answer `null` rather than throwing, and the screens say what null
/// means in their own words. A cook's screen is not a place for a stack trace:
/// «مش قادرين نعرف حالة الكابتن دلوقتي» is true whether the function is missing,
/// the connection dropped or the answer was malformed, and none of those three
/// should make her think the order itself is broken.
abstract interface class KitchenOrderRolesReader {
  Future<KitchenHandover?> handover(String orderId);
  Future<KitchenDelivery?> delivery(String requestId);

  /// The money in the captain's hand. `kitchen_delivery_view` returns the
  /// order's total, which is not the same number once a deposit exists;
  /// `kitchen_delivery_due` returns the due, and this is the only caller.
  Future<KitchenDeliveryDue?> deliveryDue(String requestId);
}

class KitchenOrderRolesApi implements KitchenOrderRolesReader {
  const KitchenOrderRolesApi(this._client);

  final SupabaseClient? _client;

  /// Who is collecting this order, and when — the cook's half.
  @override
  Future<KitchenHandover?> handover(String orderId) async {
    if (orderId.trim().isEmpty) return null;
    final Map<String, dynamic>? row = await _call(
      'kitchen_order_handover',
      <String, dynamic>{'p_order_id': orderId},
    );
    return row == null ? null : KitchenHandover.fromMap(row);
  }

  /// The two doors and the money — the captain's half.
  @override
  Future<KitchenDelivery?> delivery(String requestId) async {
    if (requestId.trim().isEmpty) return null;
    final Map<String, dynamic>? row = await _call(
      'kitchen_delivery_view',
      <String, dynamic>{'p_request_id': requestId},
    );
    return row == null ? null : KitchenDelivery.fromMap(row);
  }

  @override
  Future<KitchenDeliveryDue?> deliveryDue(String requestId) async {
    if (requestId.trim().isEmpty) return null;
    final Map<String, dynamic>? row = await _call(
      'kitchen_delivery_due',
      <String, dynamic>{'p_request_id': requestId},
    );
    return row == null ? null : KitchenDeliveryDue.fromMap(row);
  }

  Future<Map<String, dynamic>?> _call(
    String function,
    Map<String, dynamic> params,
  ) async {
    final SupabaseClient? client = _client;
    if (client == null) return null;
    try {
      final dynamic result = await client.rpc(function, params: params);
      final Map<String, dynamic>? row = result is Map<String, dynamic>
          ? result
          : result is Map
              ? Map<String, dynamic>.from(result)
              : null;
      // The function answers `{error: ...}` for a caller it refuses. A refusal
      // is not an order with empty fields: handing it on would render «لسه في
      // المطبخ» for a captain looking at somebody else's delivery.
      if (row == null || row.containsKey('error')) return null;
      return row;
    } catch (error) {
      AppLogger.instance.warning(
        'kitchen order roles: $function did not answer',
        data: <String, Object?>{'error': '$error'},
      );
      return null;
    }
  }
}
