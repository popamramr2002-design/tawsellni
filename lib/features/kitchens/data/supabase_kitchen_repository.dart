import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/json_utils.dart';
import '../domain/entities/kitchen_models.dart';
import 'kitchen_repository.dart';

/// The real kitchen backend (migration 20270107).
///
/// Every customer read goes through `kitchen_cards`, the view that carries the
/// area and nothing finer — the street address lives in `kitchen_pickup`, which
/// has no customer policy, so this repository cannot read it even by mistake.
/// Every write goes through a function: `submit_kitchen_application` for the
/// cook's form and `place_kitchen_order` for the receipt, which the server
/// computes from `kitchen_dishes` rather than trusting the client.
class SupabaseKitchenRepository implements KitchenRepository {
  SupabaseKitchenRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String? userId;

  static const String _cardColumns =
      'id, name, area, city, description, cover_url, photo_urls, is_open, '
      'min_order, delivery_fee, prep_minutes, sort_order, created_at';
  static const String _dishColumns =
      'id, kitchen_id, name, description, section, price, photo_url, available, sort_order';
  static const String _orderColumns =
      'id, user_id, kitchen_id, status, subtotal, delivery_fee, service_fee, '
      'discount, total, items, address, payment_method, created_at, slot_label, notes';

  /// Codes the database can return. Anything else becomes `generic`, so a new
  /// backend error never shows an untranslated token to a customer.
  static const Set<String> _knownCodes = <String>{
    'missing_name',
    'invalid_phone',
    'missing_area',
    'missing_cooks',
    'already_pending',
    'kitchen_not_found',
    'kitchen_closed',
    'empty_cart',
    'missing_address',
    'invalid_payment_method',
    'dish_not_found',
    'dish_unavailable',
    'invalid_qty',
    'below_min_order',
    'invalid_code',
    'unauthorized',
  };

  KitchenException _fromRow(Map<String, dynamic> row) {
    final String code = Json.str(row['error'], 'generic');
    final String reason = Json.str(row['reason']);
    final String normalized =
        reason.isNotEmpty && _knownCodes.contains(reason) ? reason : code;
    return KitchenException(
      _knownCodes.contains(normalized) ? normalized : 'generic',
      detail: reason.isEmpty ? null : reason,
    );
  }

  @override
  Future<List<Kitchen>> kitchens({String? area}) async {
    try {
      PostgrestFilterBuilder<List<Map<String, dynamic>>> query =
          client.from('kitchen_cards').select(_cardColumns);
      if (area != null && area.isNotEmpty) query = query.eq('area', area);
      final List<Map<String, dynamic>> rows =
          await query.order('sort_order').order('created_at', ascending: false);
      return rows.map(Kitchen.fromMap).toList(growable: false);
    } on PostgrestException {
      // The database answered and refused. Calling that "no connection" sends
      // the customer to check wifi that is working, so it stays a plain
      // "could not load" with a retry.
      throw const KitchenException('generic');
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<Kitchen?> kitchenById(String id) async {
    try {
      final Map<String, dynamic>? row = await client
          .from('kitchen_cards')
          .select(_cardColumns)
          .eq('id', id)
          .maybeSingle();
      return row == null ? null : Kitchen.fromMap(row);
    } on PostgrestException catch (error) {
      // A malformed id cannot name a kitchen. Postgres answers 22P02 (invalid
      // text representation) instead of returning no rows, and that is the
      // screen knowing the specific answer: there is no kitchen here. A retry
      // cannot fix it, so it must not be offered one.
      if (error.code == '22P02') return null;
      // Anything else is the database answering and refusing. Calling that "no
      // connection" sends the customer to check wifi that is working, so it
      // stays a plain "could not load" with a retry.
      throw const KitchenException('generic');
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('kitchen_dishes')
          .select(_dishColumns)
          .eq('kitchen_id', kitchenId)
          .order('sort_order')
          .order('name');
      return rows.map(KitchenDish.fromMap).toList(growable: false);
    } on PostgrestException {
      // The database answered and refused. Calling that "no connection" sends
      // the customer to check wifi that is working, so it stays a plain
      // "could not load" with a retry.
      throw const KitchenException('generic');
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<String> submitApplication(KitchenApplicationDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    try {
      final dynamic result = await client.rpc(
        'submit_kitchen_application',
        params: <String, dynamic>{
          'p_full_name': draft.fullName.trim(),
          'p_phone': draft.phone.trim(),
          'p_area': draft.area.trim(),
          'p_cooks': draft.cooks.trim(),
          'p_photo_urls': draft.photoUrls,
          'p_city': draft.city.trim().isEmpty ? null : draft.city.trim(),
        },
      );
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      if (row.containsKey('error')) throw _fromRow(row);
      final String id = Json.str(row['application_id']);
      if (id.isEmpty) throw const KitchenException('generic');
      return id;
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<KitchenOrder> placeOrder(KitchenOrderDraft draft) async {
    validateKitchenDraft(draft);
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      throw const KitchenException('unauthorized');
    }
    try {
      final dynamic result = await client.rpc(
        'place_kitchen_order',
        params: <String, dynamic>{
          'p_kitchen_id': draft.kitchenId,
          'p_items': draft.itemParams,
          'p_address': draft.address.toMap(),
          'p_payment_method': draft.paymentMethod,
          'p_delivery_slot': draft.slotLabel,
          'p_coupon_code': draft.couponCode,
          'p_idempotency_key': draft.idempotencyKey,
          'p_scheduled_at': null,
          'p_notes': draft.notes,
        },
      );
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      if (row.containsKey('error') && !row.containsKey('order_id')) {
        throw _fromRow(row);
      }
      return KitchenOrder(
        id: Json.str(row['order_id']),
        userId: uid,
        kitchenId: draft.kitchenId,
        status: kitchenOrderStatusFrom(Json.str(row['status'], 'pending')),
        subtotal: Json.dbl(row['subtotal'], draft.subtotal),
        deliveryFee: Json.dbl(row['delivery_fee']),
        serviceFee: Json.dbl(row['service_fee']),
        discount: Json.dbl(row['discount']),
        total: Json.dbl(row['total']),
        items: draft.items,
        address: draft.address,
        paymentMethod: draft.paymentMethod,
        createdAt: DateTime.now(),
        slotLabel: draft.slotLabel,
        notes: draft.notes,
      );
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<List<KitchenOrder>> orders() async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) throw const KitchenException('unauthorized');
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('kitchen_orders')
          .select(_orderColumns)
          .eq('user_id', uid)
          .order('created_at', ascending: false);
      return rows.map(KitchenOrder.fromMap).toList(growable: false);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<KitchenOrder?> orderById(String id) async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) throw const KitchenException('unauthorized');
    try {
      final Map<String, dynamic>? row = await client
          .from('kitchen_orders')
          .select(_orderColumns)
          .eq('id', id)
          .eq('user_id', uid)
          .maybeSingle();
      return row == null ? null : KitchenOrder.fromMap(row);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Stream<KitchenOrder?> watchOrder(String id) {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) {
      return Stream<KitchenOrder?>.error(const KitchenException('unauthorized'));
    }
    return client
        .from('kitchen_orders')
        .stream(primaryKey: <String>['id'])
        .eq('id', id)
        .eq('user_id', uid)
        .map((List<Map<String, dynamic>> rows) =>
            rows.isEmpty ? null : KitchenOrder.fromMap(rows.first));
  }
}
