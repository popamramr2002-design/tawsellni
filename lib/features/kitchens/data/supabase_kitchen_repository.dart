import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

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
      'id, name, area, city, description, cover_url, cook_portrait_url, photo_urls, is_open, '
      'min_order, delivery_fee, service_fee, prep_minutes, sort_order, created_at';
  static const String _dishColumns =
      'id, kitchen_id, name, description, section, price, photo_url, available, sort_order';
  static const String _orderColumns =
      'id, user_id, kitchen_id, status, subtotal, delivery_fee, service_fee, '
      'discount, total, items, address, payment_method, created_at, slot_label, notes, '
      'customer_name';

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
    // The cook's side (migration 20270108/20270110).
    'order_not_found',
    'invalid_transition',
    'not_dispatchable',
    'already_dispatched',
    'missing_pickup_point',
    'missing_location',
    'invalid_location',
    'missing_service_type',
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
  Future<KitchenRating> rating(String kitchenId) async {
    try {
      final dynamic result = await client
          .rpc('kitchen_rating', params: <String, dynamic>{'kitchen_id': kitchenId})
          .timeout(const Duration(seconds: 6));
      final Map<String, dynamic> row =
          result is List && result.isNotEmpty ? Json.map(result.first) : Json.map(result);
      return KitchenRating.fromMap(row);
    } catch (_) {
      // A rating that cannot be read is not a rating of zero. The screen hides
      // the row rather than printing a number nothing measured.
      throw const KitchenException('offline');
    }
  }

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async {
    try {
      final List<Map<String, dynamic>> rows = await client
          // `kitchen_menu`, not `kitchen_dishes`: the table's public policy asks
          // whether the kitchen is active by selecting from `kitchens`, which a
          // signed-out visitor cannot read — so the subquery is empty, the policy
          // filters every row, and the menu looks like a kitchen with no food.
          // The view answers that question the way `kitchen_cards` does for the
          // list. Her own menu (`cookMenu`) keeps reading the table.
          .from('kitchen_menu')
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
          'p_street_address':
              draft.streetAddress.trim().isEmpty ? null : draft.streetAddress.trim(),
          'p_lat': draft.lat,
          'p_lng': draft.lng,
          'p_cook_portrait_url': draft.cookPortraitUrl,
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

  // ── The cook's side ────────────────────────────────────────────────────────
  // Nothing here filters by role: the policies in 20270110 only return rows for
  // a kitchen she is a member of, and both status functions check membership
  // again inside the database. A client that lies about its kitchen id gets an
  // empty list, not somebody else's orders.

  @override
  Future<List<CookKitchen>> myKitchens() async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) return const <CookKitchen>[];
    try {
      final dynamic result = await client.rpc('my_kitchens');
      final List<dynamic> rows = result is List<dynamic> ? result : const <dynamic>[];
      return rows
          .map((dynamic row) => CookKitchen.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<List<KitchenOrder>> kitchenOrdersFor(String kitchenId) async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('kitchen_orders')
          .select(_orderColumns)
          .eq('kitchen_id', kitchenId)
          .order('created_at', ascending: false)
          .limit(50);
      return rows.map(KitchenOrder.fromMap).toList(growable: false);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<String> setOrderStatus(String orderId, String status) async {
    try {
      final dynamic result = await client.rpc(
        'set_kitchen_order_status',
        params: <String, dynamic>{'p_order_id': orderId, 'p_status': status},
      );
      return _rpcStatus(result);
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<String> dispatchOrder(String orderId) async {
    try {
      final dynamic result = await client.rpc(
        'dispatch_kitchen_order',
        params: <String, dynamic>{'p_order_id': orderId},
      );
      return _rpcStatus(result);
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  /// Both status functions answer `{...}` on success and `{error: code}` when
  /// they refuse. A refusal is a sentence the cook can act on, so it becomes the
  /// exception the screen already knows how to read — never a silent success.
  String _rpcStatus(dynamic result) {
    final Map<String, dynamic> row = result is List && result.isNotEmpty
        ? Json.map(result.first)
        : Json.map(result);
    if (row.containsKey('error')) throw _fromRow(row);
    final String status = Json.str(row['status']);
    if (status.isEmpty) throw const KitchenException('generic');
    return status;
  }

  @override
  Future<KitchenOwnerStatus> myKitchenStatus() async {
    final String? uid = userId;
    if (uid == null || uid.isEmpty) return const KitchenOwnerStatus(state: KitchenOwnerState.none);
    try {
      final dynamic result = await client
          .rpc('my_kitchen_status')
          // A read that never answers is worse than one that fails: the entry
          // would sit in limbo. Six seconds, then it is an error with a retry.
          .timeout(const Duration(seconds: 6));
      // The function returns exactly one row, always. No row is not «none» —
      // it is a read that told us nothing, and «none» would put the start
      // button back in front of a woman who has a kitchen.
      if (result is List && result.isEmpty) {
        throw const KitchenException('offline');
      }
      final Map<String, dynamic> row = result is List ? Json.map(result.first) : Json.map(result);
      return KitchenOwnerStatus.fromMap(row);
    } on TimeoutException {
      throw const KitchenException('offline');
    } catch (_) {
      // Includes the function not existing yet: that is a failure to read her
      // state, never a reason to show her the start button.
      throw const KitchenException('offline');
    }
  }

  @override
  Future<List<KitchenDish>> cookMenu(String kitchenId) async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('kitchen_dishes')
          .select(_dishColumns)
          .eq('kitchen_id', kitchenId)
          .order('section', ascending: true)
          .order('sort_order', ascending: true);
      return rows.map(KitchenDish.fromMap).toList(growable: false);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<KitchenDish> saveDish(KitchenDishDraft draft) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    try {
      final Map<String, dynamic> payload = draft.toMap();
      final Map<String, dynamic> row;
      if (draft.isNew) {
        row = await client.from('kitchen_dishes').insert(payload).select(_dishColumns).single();
      } else {
        // The kitchen id is not sent on an update: the policy already decided
        // which rows she may touch, and a dish must not move between kitchens.
        payload.remove('kitchen_id');
        row = await client
            .from('kitchen_dishes')
            .update(payload)
            .eq('id', draft.id!)
            .select(_dishColumns)
            .single();
      }
      return KitchenDish.fromMap(row);
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<void> deleteDish(String dishId) async {
    try {
      await client.from('kitchen_dishes').delete().eq('id', dishId);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<void> setDishAvailable(String dishId, bool available) async {
    try {
      await client.from('kitchen_dishes').update(<String, dynamic>{
        'available': available,
      }).eq('id', dishId);
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<void> setKitchenOpen(String kitchenId, bool open) async {
    try {
      final dynamic result = await client.rpc(
        'set_kitchen_open',
        params: <String, dynamic>{'p_kitchen_id': kitchenId, 'p_open': open},
      );
      _rpcStatus(result);
    } on KitchenException {
      rethrow;
    } catch (_) {
      throw const KitchenException('offline');
    }
  }

  @override
  Future<String> uploadKitchenPhoto(
    String kitchenId,
    Uint8List bytes,
    String extension,
    String contentType,
  ) async {
    try {
      final String path = 'kitchens/$kitchenId/${const Uuid().v4()}.$extension';
      await client.storage.from('kitchen-photos').uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(upsert: false, contentType: contentType),
          );
      return client.storage.from('kitchen-photos').getPublicUrl(path);
    } catch (_) {
      throw const KitchenException('upload_failed');
    }
  }
}
