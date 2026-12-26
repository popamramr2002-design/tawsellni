import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../vehicles/data/vehicle_type_cache.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/observability/app_logger.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import '../domain/ship_pricing.dart';
import 'shipment_repository.dart';
import '../../../core/network/realtime.dart';
import '../../captain/domain/dismissals.dart';

/// The real freight repository: `shipments` and `shipment_checkpoints`
/// (migration 0033), plus `users`/`vehicles` for the carrier card.
///
/// Every read is scoped by `rider_id` and every write is a row the RLS policies
/// already allow. The tables may not exist on a deployment that stopped at 0032,
/// so a missing table, missing checkpoint or offline device degrades to
/// `null`/empty instead of throwing.
///
/// ⚠️ Hooks only: nothing here has run against the project yet — the two
/// `ship_*` flags stay `false` until Phase 12 (DEBT-012).
class SupabaseShipmentRepository implements ShipmentRepository {
  SupabaseShipmentRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String userId;

  /// Explicit column list (DEBT-042) — shared const per table.
  static const String _shipmentColumns =
      'id, rider_id, status, tier, package_size, package_description, pickup_address, pickup_lat, pickup_lng, '
      'drop_address, drop_lat, drop_lng, distance_km, vehicle_type, payment_method, price, '
      'declared_value, add_ons, carrier_id, scheduled_at, created_at, proof_photo_url, '
      'proof_signature_url, cancel_reason, updated_at, sender_name, '
      'sender_phone, recipient_name, recipient_phone, building, apartment, '
      'floor, delivery_notes, assigned_at, payment_status, payment_deadline, '
      'payment_channel, cod_amount, platform_fee, cod_collected_at, stops_json';

  final Map<String, ShipmentCarrier> _carrierCache = <String, ShipmentCarrier>{};

  @override
  Stream<Shipment?> watchShipment(String shipmentId) => client
      .from('shipments')
      .stream(primaryKey: <String>['id'])
      .eq('id', shipmentId)
      .asyncMap((List<Map<String, dynamic>> rows) async {
        if (rows.isEmpty) return null;
        return _toShipment(rows.first);
      });

  @override
  Stream<Shipment?> watchCurrentShipment() => client
      .from('shipments')
      .stream(primaryKey: <String>['id'])
      .eq('rider_id', userId)
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> live = <Map<String, dynamic>>[
          for (final Map<String, dynamic> row in rows)
            if (ShipmentStatusX.fromDb(row['status']).isLive) row,
        ];
        if (live.isEmpty) return null;
        live.sort(
          (Map<String, dynamic> a, Map<String, dynamic> b) =>
              '${b['created_at']}'.compareTo('${a['created_at']}'),
        );
        return _toShipment(live.first);
      });

  @override
  Future<Shipment> createShipment(ShipmentBookingDraft draft) async {
    // A parcel is booked for one named vehicle: the boards filter by it, the
    // price beside each card is that vehicle's price, and a row with no vehicle
    // is a row no board can match. Refused here as well as in the form, so no
    // caller can write one.
    if (draft.vehicleKey.trim().isEmpty) {
      throw AppException(
        kArabicStrings['errorShipVehicleRequired']!,
        code: 'ship_vehicle_required',
      );
    }
    final Map<String, dynamic> row = await client
        .from('shipments')
        .insert(<String, dynamic>{
          'rider_id': userId,
          'tier': draft.tier.dbValue,
          'package_size': draft.size.dbValue,
          'pickup_lat': draft.from.lat,
          'pickup_lng': draft.from.lng,
          'pickup_address': draft.from.label,
          'drop_lat': draft.to.lat,
          'drop_lng': draft.to.lng,
          'drop_address': draft.to.label,
          'stops_json': draft.stops.map((RidePlace p) => p.toMap()).toList(),
          'distance_km': draft.quote.distanceKm,
          'package_description': draft.packageDescription.trim(),
          'vehicle_type': draft.vehicleKey,
          'add_ons': draft.addOnKeys.toList(),
          'price': draft.quote.total,
          'payment_method': draft.paymentMethod,
          'scheduled_at': draft.scheduledAt?.toUtc().toIso8601String(),
          'sender_name': draft.senderName,
          'sender_phone': draft.senderPhone,
          'recipient_name': draft.recipientName,
          'recipient_phone': draft.recipientPhone,
          'building': draft.building,
          'apartment': draft.apartment,
          'floor': draft.floor,
          'delivery_notes': draft.deliveryNotes,
          // 0054: the parcel enters the auction unassigned. `payment_method`
          // keeps the rider's chosen method code; the settlement channel is a
          // separate column, and COD rows start as `cod_to_carrier` so the
          // captain's accept RPC never touches their wallet.
          'payment_channel': draft.paymentChannel.dbValue,
          'declared_value': draft.declaredValue,
          'payment_status': draft.paymentChannel == ShipmentPaymentChannel.cod
              ? ShipmentPaymentStatus.codToCarrier.dbValue
              : ShipmentPaymentStatus.pending.dbValue,
          'cod_amount': draft.paymentChannel == ShipmentPaymentChannel.cod
              ? draft.quote.total
              : null,
          'status': ShipmentStatus.pending.dbValue,
        })
        .select(_shipmentColumns)
        .single();
    // The first checkpoint is written here, not by a trigger, so a shipment
    // created while the app is online always has a `pending` row to show.
    try {
      await client.from('shipment_checkpoints').insert(<String, dynamic>{
        'shipment_id': '${row['id']}',
        'name': ShipmentStatus.pending.label,
        'status': ShipmentStatus.pending.dbValue,
      });
    } catch (_) {
      // A deployment without 0033 keeps working; the tracking screen falls back
      // to the `created_at` timestamp.
    }
    return _toShipment(Map<String, dynamic>.from(row));
  }

  @override
  Future<void> cancelShipment(String shipmentId, {String? reason}) async {
    await client.from('shipments').update(<String, dynamic>{
      'status': ShipmentStatus.cancelled.dbValue,
      if (reason != null && reason.isNotEmpty) 'cancel_reason': reason,
    }).eq('id', shipmentId).eq('rider_id', userId);
  }

  @override
  Stream<List<Shipment>> watchAvailableShipments() => client
      .from('shipments')
      .stream(primaryKey: <String>['id'])
      .asyncMap((List<Map<String, dynamic>> rows) async {
        // No `.eq` on purpose. supabase passes `.eq` filters to the realtime
        // channel as a *server-side* filter, so the update that takes a parcel
        // out of `pending` is never delivered: the cached list keeps showing a
        // parcel that another courier took, or that this one just accepted, until
        // the screen is rebuilt. Reading every row RLS allows and filtering here
        // is what lets a row leave the list when its status moves on.
        final List<Map<String, dynamic>> open = <Map<String, dynamic>>[
          for (final Map<String, dynamic> row in rows)
            if (row['carrier_id'] == null &&
                ShipmentStatusX.fromDb(row['status']) == ShipmentStatus.pending)
              row,
        ];
        open.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            '${b['created_at']}'.compareTo('${a['created_at']}'));

        // A parcel this captain put away stays away until the sender changes it.
        final Map<String, DateTime> dismissedAt = <String, DateTime>{};
        try {
          final List<dynamic> said = await client
              .from('shipment_dismissals')
              .select('shipment_id, shipment_updated_at, source')
              .eq('captain_id', userId);
          for (final dynamic raw in said) {
            if (raw is! Map) continue;
            // A courier's refusal is a record, not a put-away: his rule is that
            // the parcel comes back to him on the next refresh.
            if (DismissalSource.fromDb(raw['source']) == DismissalSource.refused) {
              continue;
            }
            final DateTime? at = _dateOrNull(raw['shipment_updated_at']);
            if (at != null) dismissedAt['${raw['shipment_id']}'] = at;
          }
        } catch (_) {
          // No dismissal table on this deployment: every parcel shows, which is
          // what the board did before the button existed.
        }
        open.removeWhere((Map<String, dynamic> row) {
          // The same rule the request board uses, from one function: the two
          // dismissal tables must expire together or a captain sees work he
          // already put away.
          return stillDismissed(
            dismissedAt: dismissedAt['${row['id']}'],
            changedAt: _dateOrNull(row['updated_at']),
          );
        });

        return <Shipment>[
          for (final Map<String, dynamic> row in open) await _toShipment(row),
        ];
      })
      .keepOnChannelFailure();

  @override
  Stream<List<Shipment>> watchMyShipments() => client
      .from('shipments')
      .stream(primaryKey: <String>['id'])
      // `carrier_id` never changes on a row, so a server-side filter is safe
      // here: every later status change still matches it and is delivered.
      .eq('carrier_id', userId)
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> mine = <Map<String, dynamic>>[
          for (final Map<String, dynamic> row in rows)
            if (row['carrier_id'] != null &&
                ShipmentStatusX.fromDb(row['status']).isLive)
              row,
        ];
        mine.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            '${b['assigned_at'] ?? b['created_at']}'
                .compareTo('${a['assigned_at'] ?? a['created_at']}'));
        return <Shipment>[
          for (final Map<String, dynamic> row in mine) await _toShipment(row),
        ];
      })
      .keepOnChannelFailure();

  @override
  Stream<List<Shipment>> watchSentShipments() => client
      .from('shipments')
      .stream(primaryKey: <String>['id'])
      // `rider_id`, not `sender_id`: `shipments` has never had a `sender_id`
      // column (0033 creates `rider_id`, and 0042's compat view exists because
      // this exact mistake was already made once). Filtering on a column that
      // does not exist makes PostgREST answer 42703, the stream errors, and the
      // screen reads the error as an empty list — «شحناتي (0)» for every rider
      // on every account, with a parcel or without one. The sender's identity
      // is `rider_id`; `sender_name` and `sender_phone` are display fields.
      .eq('rider_id', userId)
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> mine = <Map<String, dynamic>>[
          for (final Map<String, dynamic> row in rows) row,
        ];
        // Newest first, and every status: the screen splits current from
        // finished itself, so a delivered parcel must not be filtered out here.
        mine.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
            '${b['created_at']}'.compareTo('${a['created_at']}'));
        return <Shipment>[
          for (final Map<String, dynamic> row in mine) await _toShipment(row),
        ];
      })
      .keepOnChannelFailure();

  @override
  Future<void> dismissShipment(
    String shipmentId, {
    DismissalSource source = DismissalSource.putAway,
  }) async {
    // The record, not a session hide: `shipment_dismissals` remembers the parcel
    // and the version of it this captain said no to, so it does not come back on
    // the next app open and does come back if the sender changes it.
    //
    // The courier's refusal writes the same row with source 'refused': it is a
    // record for the owner, and `watchAvailableShipments` leaves those rows out
    // of the hide so the parcel still returns to him on his next refresh.
    await client.rpc('dismiss_shipment', params: <String, dynamic>{
      'p_shipment_id': shipmentId,
      'p_source': source.db,
    });
  }

  @override
  Future<void> undismissShipment(String shipmentId) async {
    await client
        .from('shipment_dismissals')
        .delete()
        .eq('shipment_id', shipmentId)
        .eq('captain_id', userId);
  }

  @override
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId) =>
      _rpc('captain_accept_shipment', shipmentId);

  @override
  @override
  Future<List<ShipmentReturnReason>> returnReasons() async {
    try {
      final List<Map<String, dynamic>> rows = await client
          .from('shipment_return_reasons')
          .select('code, label_ar, fault')
          .eq('active', true)
          .order('sort_order');
      return rows.map(ShipmentReturnReason.fromMap).toList(growable: false);
    } catch (_) {
      // A courier who cannot load the list must still be able to cancel: the
      // sheet falls back to a route with no reason rather than blocking.
      return const <ShipmentReturnReason>[];
    }
  }

  Future<ShipmentActionOutcome> cancelAsCourier(
    String shipmentId, {
    String route = 'return',
    String? reason,
  }) async {
    final dynamic result = await client.rpc(
      'courier_cancel_shipment',
      params: <String, dynamic>{
        'p_shipment_id': shipmentId,
        'p_route': route,
        'p_reason': reason,
      },
    );
    if (result is! Map) return const ShipmentActionOutcome(error: 'empty_response');
    return ShipmentActionOutcome.fromJson(Map<String, dynamic>.from(result));
  }

  @override
  Future<ShipmentActionOutcome> confirmReturn(String shipmentId) =>
      _rpc('sender_confirm_return', shipmentId);

  @override
  Future<ShipmentActionOutcome> pickupShipment(String shipmentId) =>
      _rpc('captain_pickup_shipment', shipmentId);

  @override
  Future<ShipmentActionOutcome> markInTransit(String shipmentId) =>
      _rpc('captain_mark_in_transit', shipmentId);

  @override
  Future<ShipmentActionOutcome> markOutForDelivery(String shipmentId) =>
      _rpc('captain_mark_out_for_delivery', shipmentId);

  @override
  Future<ShipmentActionOutcome> payShipment(String shipmentId) =>
      _rpc('captain_pay_shipment', shipmentId);

  @override
  Future<ShipmentActionOutcome> collectCod(String shipmentId) =>
      _rpc('captain_collect_cod', shipmentId);

  @override
  Future<ShipmentActionOutcome> deliverShipment(String shipmentId, {String? proofPhotoUrl}) async {
    final dynamic result = await client.rpc(
      'captain_deliver_shipment',
      params: <String, dynamic>{
        'p_shipment_id': shipmentId,
        'p_proof_photo_url': proofPhotoUrl,
      },
    );
    if (result is! Map) {
      return const ShipmentActionOutcome(error: 'empty_response');
    }
    return ShipmentActionOutcome.fromJson(Map<String, dynamic>.from(result));
  }

  /// The three 0054 functions all take `p_shipment_id` and answer a jsonb
  /// object; a missing function (a deployment stopped at 0053) becomes a
  /// readable error instead of a screen that never resolves.
  Future<ShipmentActionOutcome> _rpc(String name, String shipmentId) async {
    final dynamic result = await client.rpc(
      name,
      params: <String, dynamic>{'p_shipment_id': shipmentId},
    );
    if (result is! Map) {
      return const ShipmentActionOutcome(error: 'empty_response');
    }
    return ShipmentActionOutcome.fromJson(Map<String, dynamic>.from(result));
  }

  Future<Shipment> _toShipment(Map<String, dynamic> row) async {
    final String id = '${row['id']}';
    final RideTier tier = RideTierX.fromDb(row['tier']);
    // `shipments.vehicle_type` stores the catalogue key (`quarter_ton`); the
    // card must show the Arabic label the booking screen showed («ربع نقل»).
    // Resolved through the catalogue so a row still holding a legacy key
    // (`car`, `motorcycle`) reads as the surviving one, and the boards can
    // compare it with the vehicle the captain activated.
    final String vehicleKey = VehicleTypeCache.resolve('${row['vehicle_type'] ?? ''}');
    final Map<ShipmentStatus, DateTime> transitions = await _transitionsOf(id, row, tier);
    final ShipmentCarrier? carrier = await _carrierFor(row['carrier_id']);
    return Shipment(
      id: id,
      status: ShipmentStatusX.fromDb(row['status']),
      tier: tier,
      size: ShipmentSizeX.fromDb(row['package_size']),
      from: RidePlace(
        label: '${row['pickup_address'] ?? ''}',
        lat: _dbl(row['pickup_lat']),
        lng: _dbl(row['pickup_lng']),
      ),
      to: RidePlace(
        label: '${row['drop_address'] ?? ''}',
        lat: _dbl(row['drop_lat']),
        lng: _dbl(row['drop_lng']),
      ),
      stops: _stopsFrom(row['stops_json']),
      vehicleKey: vehicleKey,
      vehicleLabel: VehicleTypeCache.labelOf(vehicleKey),
      paymentMethod: '${row['payment_method'] ?? 'cash'}',
      price: _dbl(row['price']),
      distanceKm: _dbl(row['distance_km']),
      packageDescription: '${row['package_description'] ?? ''}',
      declaredValue: _dbl(row['declared_value']),
      addOnKeys: _stringList(row['add_ons']),
      carrier: carrier,
      transitions: transitions,
      scheduledAt: _dateOrNull(row['scheduled_at']),
      createdAt: _dateOrNull(row['created_at']),
      deliveredAt: transitions[ShipmentStatus.delivered],
      proofPhotoUrl: row['proof_photo_url'] == null ? null : '${row['proof_photo_url']}',
      proofSignatureUrl:
          row['proof_signature_url'] == null ? null : '${row['proof_signature_url']}',
      notes: '${row['cancel_reason'] ?? ''}',
      carrierId: '${row['carrier_id'] ?? ''}',
      riderId: '${row['rider_id'] ?? ''}',
      assignedAt: _dateOrNull(row['assigned_at']),
      paymentStatus: ShipmentPaymentStatusX.fromDb(row['payment_status']),
      paymentChannel: ShipmentPaymentChannelX.fromDb(row['payment_channel']),
      paymentDeadline: _dateOrNull(row['payment_deadline']),
      codAmount: row['cod_amount'] == null ? null : _dbl(row['cod_amount']),
      platformFee: row['platform_fee'] == null ? null : _dbl(row['platform_fee']),
      codCollectedAt: _dateOrNull(row['cod_collected_at']),
      senderName: '${row['sender_name'] ?? ''}',
      senderPhone: '${row['sender_phone'] ?? ''}',
      recipientName: '${row['recipient_name'] ?? ''}',
      recipientPhone: '${row['recipient_phone'] ?? ''}',
      building: '${row['building'] ?? ''}',
      apartment: '${row['apartment'] ?? ''}',
      floor: '${row['floor'] ?? ''}',
      deliveryNotes: '${row['delivery_notes'] ?? ''}',
      serviceFee: 0,
    );
  }

  /// `shipment_checkpoints` rows → the transitions map the model wants.
  Future<Map<ShipmentStatus, DateTime>> _transitionsOf(
    String shipmentId,
    Map<String, dynamic> row,
    RideTier tier,
  ) async {
    final Map<ShipmentStatus, DateTime> result = <ShipmentStatus, DateTime>{};
    try {
      final List<dynamic> rows = await client
          .from('shipment_checkpoints')
          .select('status, timestamp')
          .eq('shipment_id', shipmentId)
          .order('timestamp');
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final ShipmentStatus status = ShipmentStatusX.fromDb(raw['status']);
        final DateTime? at = _dateOrNull(raw['timestamp']);
        if (at != null) result[status] = at;
      }
    } catch (_) {
      // No 0033 on this deployment: fall back to the row timestamps below.
    }
    final DateTime? createdAt = _dateOrNull(row['created_at']);
    if (createdAt != null) result.putIfAbsent(ShipmentStatus.pending, () => createdAt);
    // The tier's earlier steps inherit the creation time so the timeline never
    // shows a reached step without a time.
    final int index = ShipmentTimeline.indexOf(ShipmentStatusX.fromDb(row['status']), tier);
    if (index > 0) {
      final DateTime? fallback =
          _dateOrNull(row['updated_at']) ?? _dateOrNull(row['created_at']);
      if (fallback != null) {
        for (int i = 1; i <= index; i++) {
          result.putIfAbsent(ShipmentTimeline.forTier(tier)[i], () => fallback);
        }
      }
    }
    return result;
  }

  Future<ShipmentCarrier?> _carrierFor(Object? carrierId) async {
    if (carrierId == null) return null;
    final String id = '$carrierId';
    final ShipmentCarrier? cached = _carrierCache[id];
    if (cached != null) return cached;
    try {
      final dynamic user =
          await client.from('users').select('name, photo_url, rating').eq('id', id).maybeSingle();
      final dynamic vehicle = await client
          .from('vehicles')
          .select('model, plate')
          .eq('captain_id', id)
          .maybeSingle();
      final Map<String, dynamic> userMap =
          user is Map ? Map<String, dynamic>.from(user) : <String, dynamic>{};
      final Map<String, dynamic> vehicleMap =
          vehicle is Map ? Map<String, dynamic>.from(vehicle) : <String, dynamic>{};
      final ShipmentCarrier carrier = ShipmentCarrier(
        id: id,
        name: '${userMap['name'] ?? 'ناقل'}',
        photoUrl: userMap['photo_url'] == null ? null : '${userMap['photo_url']}',
        rating: _dbl(userMap['rating'], fallback: 5),
        vehicleModel: '${vehicleMap['model'] ?? ''}',
        plate: '${vehicleMap['plate'] ?? ''}',
      );
      _carrierCache[id] = carrier;
      return carrier;
    } catch (error, stack) {
      AppLogger.instance.error('shipment_carrier_read_failed', error: error, stack: stack);
      return null;
    }
  }

  static List<String> _stringList(Object? value) {
    if (value is List) {
      return <String>[for (final Object? item in value) if (item != null) '$item'];
    }
    return const <String>[];
  }

  static double _dbl(Object? value, {double fallback = 0}) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? fallback;
  }

  static DateTime? _dateOrNull(Object? value) {
    if (value == null) return null;
    return DateTime.tryParse('$value')?.toLocal();
  }

  static List<RidePlace> _stopsFrom(Object? value) {
    if (value is! List) return const <RidePlace>[];
    final List<RidePlace> result = <RidePlace>[];
    for (final dynamic item in value) {
      if (item is! Map) continue;
      final Map<String, dynamic> map = Map<String, dynamic>.from(item);
      final String label = '${map['address'] ?? map['label'] ?? ''}';
      final double lat = _dbl(map['lat']);
      final double lng = _dbl(map['lng']);
      if (label.trim().isEmpty && lat == 0 && lng == 0) continue;
      result.add(RidePlace(label: label, lat: lat, lng: lng));
    }
    return List<RidePlace>.unmodifiable(result);
  }
}
