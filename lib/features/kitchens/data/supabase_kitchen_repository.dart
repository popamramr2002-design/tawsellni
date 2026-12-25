import 'dart:async';
import 'dart:developer' as developer;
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
/// The code a failed server call gets.
///
/// Every write used to collapse into `offline`, so a refused write, a broken
/// server and a dead connection all read as «مفيش اتصال» — and the cook's
/// closing of her kitchen showed «حصلت مشكلة» with nothing in it she could act
/// on. A `PostgrestException` means the server **answered**: either it refused
/// (SQLSTATE 42501, a policy saying no) or it failed. Those are three different
/// sentences and the screen should be able to say which one happened.
String kitchenServerCode(PostgrestException error) {
  // PostgREST puts the SQLSTATE in `code`; a policy refusal is 42501.
  if (error.code == '42501') return 'unauthorized';
  return 'server_error';
}

/// The `{error: code}` a kitchen RPC answered with, or null when it succeeded.
///
/// **The only shape these functions share is the error.** They do not share a
/// success payload: the order functions answer `{status}`, `set_kitchen_open`
/// answers `{kitchen_id, is_open}`, the application answers `{application_id}`
/// and placing an order answers a money receipt. So the only thing worth
/// reading in one helper is `{error: code}`.
///
/// A shared "did it work" helper that reads a **success** field is a bug waiting
/// for the next function that returns a different one — which is exactly what
/// `_rpcStatus` was: it required `status`, `set_kitchen_open` never sent one, and
/// every successful close of a kitchen threw «حصلت مشكلة» while the database had
/// already closed it.
String? kitchenSwitchError(dynamic result) {
  final Map<String, dynamic> row = result is List && result.isNotEmpty
      ? Json.map(result.first)
      : Json.map(result);
  if (!row.containsKey('error')) return null;
  final String code = Json.str(row['error'], 'generic');
  return code.isEmpty ? 'generic' : code;
}

class SupabaseKitchenRepository implements KitchenRepository {
  SupabaseKitchenRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String? userId;

  static const String _cardColumns =
      'id, name, area, city, description, cover_url, cook_portrait_url, photo_urls, is_open, '
      'min_order, delivery_fee, service_fee, prep_minutes, sort_order, created_at';
  /// The table's own columns, for the cook's menu and her writes.
  static const String _dishColumns =
      'id, kitchen_id, name, description, section, price, photo_url, available, sort_order, '
      'prep_minutes, unit, is_today';

  /// What the customer's `kitchen_menu` view carries. It does not carry
  /// `is_today`: that flag lives in its own view (20270216), because production's
  /// menu view is not this branch's to rebuild.
  static const String _menuColumns =
      'id, kitchen_id, name, description, section, price, photo_url, available, sort_order, '
      'prep_minutes, unit';
  static const String _orderColumns =
      'id, user_id, kitchen_id, status, subtotal, delivery_fee, service_fee, '
      'discount, total, items, address, payment_method, created_at, slot_label, notes, '
      'customer_name, ready_at';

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
    } on PostgrestException catch (error) {
      // The database answered and refused. That is not "no connection": a policy
      // saying no is `unauthorized` and anything else is the server failing, and
      // both say more than a shrug did. One clause, not two — a second
      // `on PostgrestException` below this one is dead code, which is how the
      // first cut of this fix silently switched itself off.
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
      // Anything else is the database answering and refusing. That is not "no
      // connection": a policy saying no is `unauthorized` and anything else is
      // the server failing. One clause, not two — a second `on
      // PostgrestException` below this one is dead code.
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<double?> depositFor(double total) async {
    try {
      final dynamic result = await client.rpc(
        'kitchen_deposit_for',
        params: <String, dynamic>{'p_total': total},
      );
      if (result == null) return null;
      return (result as num).toDouble();
    } catch (error) {
      // A deposit that cannot be read is a step that does not appear. The server
      // prices the real one when the order is placed, and refuses if a panel row
      // is missing — that refusal is the truth, this is only the preview.
      developer.log('deposit preview failed', name: 'kitchens', error: error);
      return null;
    }
  }

  @override
  Future<Map<String, DishExtras>> dishExtras(String kitchenId) async {
    try {
      // `!inner` on the dish, so the filter is on the dish's kitchen and the
      // rows come back already scoped to one menu.
      final List<Map<String, dynamic>> sizeRows = await client
          .from('dish_sizes')
          .select('id, dish_id, name, unit, price, available, sort_order, kitchen_dishes!inner(kitchen_id)')
          .eq('kitchen_dishes.kitchen_id', kitchenId)
          .order('sort_order');
      final List<Map<String, dynamic>> addonRows = await client
          .from('dish_addons')
          .select('id, dish_id, name, price, available, sort_order, kitchen_dishes!inner(kitchen_id)')
          .eq('kitchen_dishes.kitchen_id', kitchenId)
          .order('sort_order');

      final Map<String, List<Map<String, dynamic>>> sizes = <String, List<Map<String, dynamic>>>{};
      for (final Map<String, dynamic> row in sizeRows) {
        sizes.putIfAbsent(Json.str(row['dish_id']), () => <Map<String, dynamic>>[]).add(row);
      }
      final Map<String, List<Map<String, dynamic>>> addons = <String, List<Map<String, dynamic>>>{};
      for (final Map<String, dynamic> row in addonRows) {
        addons.putIfAbsent(Json.str(row['dish_id']), () => <Map<String, dynamic>>[]).add(row);
      }

      final Set<String> dishIds = <String>{...sizes.keys, ...addons.keys};
      return <String, DishExtras>{
        for (final String id in dishIds)
          id: DishExtras.fromMaps(
            sizes: sizes[id] ?? const <Map<String, dynamic>>[],
            addons: addons[id] ?? const <Map<String, dynamic>>[],
          ),
      };
    } on PostgrestException catch (error) {
      developer.log('dish extras failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    }
  }

  @override
  Future<List<String>> dishSections() async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('dish_sections')
          .select('name')
          .eq('active', true)
          .order('sort_order')
          .order('name');
      return rows.map((Map<String, dynamic> r) => Json.str(r['name'])).toList(growable: false);
    } on PostgrestException catch (error) {
      developer.log('dish sections failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    }
  }

  @override
  Future<List<String>> dishUnits() async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('dish_units')
          .select('name')
          .eq('active', true)
          .order('sort_order')
          .order('name');
      return rows.map((Map<String, dynamic> r) => Json.str(r['name'])).toList(growable: false);
    } on PostgrestException catch (error) {
      developer.log('dish units failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    }
  }

  /// Stamps today's flag onto a menu read. A failed read is every dish not today,
  /// which is the honest answer: nothing is promised as cooked today when the
  /// list of what was cooked cannot be read.
  Future<List<KitchenDish>> _withTodayFlags(String kitchenId, List<KitchenDish> dishes) async {
    if (dishes.isEmpty) return dishes;
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('kitchen_dish_today')
          .select('id, is_today')
          .eq('kitchen_id', kitchenId);
      final Set<String> today = <String>{
        for (final Map<String, dynamic> row in rows)
          if (Json.boolean(row['is_today'])) Json.str(row['id']),
      };
      if (today.isEmpty) return dishes;
      return <KitchenDish>[
        for (final KitchenDish dish in dishes)
          today.contains(dish.id)
              ? KitchenDish(
                  id: dish.id,
                  kitchenId: dish.kitchenId,
                  name: dish.name,
                  description: dish.description,
                  section: dish.section,
                  price: dish.price,
                  photoUrl: dish.photoUrl,
                  available: dish.available,
                  sortOrder: dish.sortOrder,
                  prepMinutes: dish.prepMinutes,
                  unit: dish.unit,
                  isToday: true,
                )
              : dish,
      ];
    } catch (_) {
      return dishes;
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
          .select(_menuColumns)
          .eq('kitchen_id', kitchenId)
          .order('sort_order')
          .order('name');
      return rows.map(KitchenDish.fromMap).toList(growable: false);
    } on PostgrestException catch (error) {
      // The database answered and refused. That is not "no connection": a policy
      // saying no is `unauthorized` and anything else is the server failing, and
      // both say more than a shrug did. One clause, not two — a second
      // `on PostgrestException` below this one is dead code, which is how the
      // first cut of this fix silently switched itself off.
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  @override
  Future<String?> declarationText() async {
    try {
      final dynamic text = await client.rpc(
        'kitchen_declaration_text',
        params: <String, dynamic>{'p_version': '2026-12'},
      );
      return text is String && text.trim().isNotEmpty ? text : null;
    } catch (error, stack) {
      developer.log('declaration text failed', name: 'kitchens', error: error, stackTrace: stack);
      return null;
    }
  }

  @override
  Future<void> recordDeclaration(String applicationId) async {
    final dynamic row = await client.rpc(
      'record_kitchen_declaration',
      params: <String, dynamic>{'p_application_id': applicationId, 'p_version': '2026-12'},
    );
    if (row is Map && row['error'] != null) {
      throw KitchenException(row['error'].toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
          // 20270204: what he chose to pay now. The server refuses a value that
          // is not on the admin's list rather than trusting the client.
          'p_paid_percent': draft.paidPercent,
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
      dynamic result = await client.rpc('my_kitchens');
      List<dynamic> rows = result is List<dynamic> ? result : const <dynamic>[];

      // Empty is ambiguous on purpose: it can mean "no kitchen" or "a kitchen
      // whose member row the operator has not written yet", and the second is
      // what a cook sees on the morning her application is approved. So ask the
      // database to link her by her own phone (20270175) and read again. The
      // call is idempotent and returns {linked:false, reason:...} when it is not
      // hers to make, so a customer who opens /cook costs one round trip and
      // nothing else.
      if (rows.isEmpty) {
        final dynamic claim = await client.rpc('claim_my_kitchen');
        final bool linked = claim is Map && claim['linked'] == true;
        if (linked) {
          final dynamic again = await client.rpc('my_kitchens');
          rows = again is List<dynamic> ? again : const <dynamic>[];
        }
      }

      return rows
          .map((dynamic row) => CookKitchen.fromMap(Json.map(row)))
          .toList(growable: false);
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<DateTime?> reviseReadyTime(String orderId, int prepMinutes) async {
    try {
      final dynamic result = await client.rpc(
        'revise_kitchen_order_ready_time',
        params: <String, dynamic>{
          'p_order_id': orderId,
          'p_prep_minutes': prepMinutes,
        },
      );
      final Map<String, dynamic> row =
          result is List && result.isNotEmpty ? Json.map(result.first) : Json.map(result);
      // A refusal is a sentence she can act on, never a silent success.
      if (row.containsKey('error')) throw _fromRow(row);
      return Json.dateOrNull(row['ready_at']);
    } on KitchenException {
      rethrow;
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
      final List<KitchenDish> dishes =
          rows.map(KitchenDish.fromMap).toList(growable: false);
      return _withTodayFlags(kitchenId, dishes);
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<void> deleteDish(String dishId) async {
    try {
      await client.from('kitchen_dishes').delete().eq('id', dishId);
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<void> setDishAvailable(String dishId, bool available) async {
    try {
      await client.from('kitchen_dishes').update(<String, dynamic>{
        'available': available,
      }).eq('id', dishId);
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<void> setKitchenHours(String kitchenId, List<KitchenHoursDay> days) async {
    try {
      final dynamic result = await client.rpc(
        'set_kitchen_hours',
        params: <String, dynamic>{
          'p_kitchen_id': kitchenId,
          'p_days': days.map((KitchenHoursDay d) => d.toMap()).toList(),
        },
      );
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      if (row.containsKey('error')) throw _fromRow(row);
    } on KitchenException {
      rethrow;
    } catch (error, stack) {
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<List<KitchenHoursDay>> kitchenHours(String kitchenId) async {
    try {
      final List<dynamic> rows = await client
          .from('kitchen_hours')
          .select('weekday, opens_at, closes_at')
          .eq('kitchen_id', kitchenId)
          .order('weekday');
      return rows
          .map((dynamic row) => KitchenHoursDay.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error, stack) {
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<void> setKitchenOpen(String kitchenId, bool open) async {
    try {
      final dynamic result = await client.rpc(
        'set_kitchen_open',
        params: <String, dynamic>{'p_kitchen_id': kitchenId, 'p_open': open},
      );
      // `set_kitchen_open` answers `{kitchen_id, is_open}`. It has no `status`
      // field — and running it through `_rpcStatus`, which is written for the
      // order functions that do answer `{status}`, made **every successful call
      // throw** `KitchenException('generic')`. The database closed the kitchen
      // and the screen said «حصلت مشكلة. إعادة المحاولة بعد لحظة.», then kept the
      // old switch position because the refresh after it never ran. Only the
      // error shape is common to the kitchen functions, so only that is read.
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      if (row.containsKey('error')) throw _fromRow(row);
    } on KitchenException {
      rethrow;
    } on PostgrestException catch (error) {
      developer.log('kitchen rpc refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      // The cause is kept, not discarded. Throwing a bare `offline` threw away
      // the only evidence there was: a timeout, a malformed response and a real
      // bug all came out as the same sentence, and the cook was told to retry
      // something nobody could name.
      developer.log('kitchen rpc failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<List<KitchenChangeRequest>> myKitchenChangeRequests() async {
    try {
      final dynamic result = await client.rpc('my_kitchen_change_requests');
      final List<dynamic> rows = result is List<dynamic> ? result : const <dynamic>[];
      return rows
          .map((dynamic row) => KitchenChangeRequest.fromMap(Json.map(row)))
          .toList(growable: false);
    } on PostgrestException catch (error) {
      developer.log('kitchen change requests refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      developer.log('kitchen change requests failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<KitchenChangeRequest> submitKitchenChange(
      String kitchenId,
      KitchenChangeDraft draft,
    ) async {
    final String? problem = draft.firstProblem;
    if (problem != null) throw KitchenException(problem);
    try {
      final dynamic result = await client.rpc(
        'submit_kitchen_change',
        params: <String, dynamic>{
          'p_kitchen_id': kitchenId,
          'p_payload': draft.toPayload(),
        },
      );
      // Only the error shape is shared with the rest of the kitchen functions.
      final String? error = kitchenSwitchError(result);
      if (error != null) throw KitchenException(error);
      final Map<String, dynamic> row = result is List && result.isNotEmpty
          ? Json.map(result.first)
          : Json.map(result);
      return KitchenChangeRequest.fromMap(row);
    } on KitchenException {
      rethrow;
    } on PostgrestException catch (error) {
      developer.log('submit_kitchen_change refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      developer.log('submit_kitchen_change failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
    }
  }

  @override
  Future<void> withdrawKitchenChange(String requestId) async {
    try {
      final dynamic result = await client.rpc(
        'withdraw_kitchen_change',
        params: <String, dynamic>{'p_request_id': requestId},
      );
      final String? error = kitchenSwitchError(result);
      if (error != null) throw KitchenException(error);
    } on KitchenException {
      rethrow;
    } on PostgrestException catch (error) {
      developer.log('withdraw_kitchen_change refused or failed', name: 'kitchens', error: error);
      throw KitchenException(kitchenServerCode(error), detail: error.toString());
    } catch (error, stack) {
      developer.log('withdraw_kitchen_change failed', name: 'kitchens', error: error, stackTrace: stack);
      throw KitchenException('offline', detail: error.toString());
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
