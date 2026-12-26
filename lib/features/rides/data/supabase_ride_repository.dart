import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/cache/app_cache.dart';
import '../../../core/logic/tier_detector.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/resilience/idempotency_key.dart';
import '../../safety/data/safety_settings.dart';
import '../../safety/domain/sos_alert_policy.dart';
import '../domain/entities/ride_models.dart';
import 'ride_repository.dart';
import '../../../core/network/realtime.dart';

/// The real repository: `requests`, `trips`, `trip_locations`, `messages`,
/// `governorates` and `neighborhoods`.
///
/// Every read is scoped by the signed-in user (`rider_id`) and every write is a
/// row the RLS policies already allow; nothing here trusts an id coming from a
/// widget. A missing captain row, an offline device or a table that is not part
/// of the deployment degrades to `null`/empty instead of throwing, so the
/// screens keep their loading and error states meaningful.
class SupabaseRideRepository implements RideRepository {
  SupabaseRideRepository({required this.client, this.userId});

  final SupabaseClient client;
  final String? userId;

  final Map<String, RideCaptain> _captainCache = <String, RideCaptain>{};
  final Map<String, Map<String, dynamic>?> _tripCache = <String, Map<String, dynamic>?>{};

  /// `requests.guest_name` / `guest_phone` are added by the
  /// `20261206_requests_guest_rider` migration. A database that has not run it
  /// rejects any reference to those columns with 42703, so probe once per
  /// process and omit them (graceful degradation) when they are absent.
  static bool _guestColumnsChecked = false;
  static bool _guestColumnsSupported = false;

  /// Explicit column list (DEBT-042) — shared const per table.
  static const String _requestColumns =
      'id, rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address, '
      'drop_lat, drop_lng, drop_address, stops_json, trip_mode, notes, distance_km, '
      'duration_min, suggested_price, rider_price, scheduled_at, status, market_order_id, '
      'created_at, payment_method, tier, safety_snapshot, ride_pin, audio_recording_url, '
      'shared_with, sos_triggered_at, ride_pin_attempts, ride_pin_locked_until, idempotency_key, '
      'cancel_reason, female_only_relaxed';

  /// `requests.service_type_id` is required: the tier decides which service row
  /// the request belongs to (`inside_city` for intra, `travel` otherwise).
  static const Map<RideTier, String> _serviceCodeByTier = <RideTier, String>{
    RideTier.intra: 'inside_city',
    RideTier.inter: 'travel',
    RideTier.travel: 'travel',
  };

  @override
  Future<List<Governorate>> governorates() async {
    // ADR-003: the area catalogue changes a few times a month.
    final Object? cached = AppCache.governorates.get('all');
    if (cached is List<Governorate>) return cached;
    final List<dynamic> rows = await client
        .from('governorates')
        .select('id, code, name_ar, lat, lng, sort_order')
        .eq('active', true)
        .order('sort_order');
    final List<Governorate> result = <Governorate>[
      for (final dynamic row in rows)
        if (row is Map) Governorate.fromMap(Map<String, dynamic>.from(row)),
    ];
    AppCache.governorates.set('all', result);
    return result;
  }

  @override
  Future<List<Neighborhood>> neighborhoods(String governorateId) async {
    final Object? cached = AppCache.neighborhoods.get(governorateId);
    if (cached is List<Neighborhood>) return cached;
    final List<dynamic> rows = await client
        .from('neighborhoods')
        .select('id, governorate_id, name_ar, lat, lng, sort_order')
        .eq('governorate_id', governorateId)
        .eq('active', true)
        .order('sort_order');
    final List<Neighborhood> result = <Neighborhood>[
      for (final dynamic row in rows)
        if (row is Map) Neighborhood.fromMap(Map<String, dynamic>.from(row)),
    ];
    AppCache.neighborhoods.set(governorateId, result);
    return result;
  }

  @override
  Stream<Ride?> watchRide(String rideId) {
    // A signed-out rider has no SELECT on `requests` (20270146 dropped the
    // guest policy and revoked the grant), so realtime is not available to it.
    // The tracking screen polls the security-definer read instead.
    if (userId == null) return _watchGuestRide(rideId);
    return client
        .from('requests')
        .stream(primaryKey: <String>['id'])
        .eq('id', rideId)
        .keepOnChannelFailure()
        .asyncMap((List<Map<String, dynamic>> rows) async {
          if (rows.isEmpty) return null;
          return _toRide(rows.first);
        });
  }

  /// Guest tracking: `get_guest_request` returns the tracking columns only, so
  /// the ride is polled rather than streamed. The loop ends when the ride
  /// reaches a final status, which is also when the screen stops caring.
  Stream<Ride?> _watchGuestRide(String rideId) async* {
    while (true) {
      Map<String, dynamic>? row = await _guestRequestRow(rideId);
      for (int attempt = 0; row == null && attempt < 2; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        row = await _guestRequestRow(rideId);
      }
      if (row == null) {
        yield null;
        return;
      }
      yield await _toRide(row);
      if (!_isLive(row['status'])) return;
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }

  Future<Map<String, dynamic>?> _guestRequestRow(String rideId) async {
    try {
      final dynamic rows = await client.rpc(
        'get_guest_request',
        params: <String, dynamic>{'p_id': rideId},
      );
      if (rows is List && rows.isNotEmpty && rows.first is Map) {
        return Map<String, dynamic>.from(rows.first as Map);
      }
    } catch (_) {
      // Treated as "not there yet"; the caller retries before giving up.
    }
    return null;
  }

  @override
  Stream<Ride?> watchCurrentRide() {
    if (userId == null) return Stream<Ride?>.value(null);
    return client
      .from('requests')
      .stream(primaryKey: <String>['id'])
      .eq('rider_id', userId!)
      .keepOnChannelFailure()
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> live = <Map<String, dynamic>>[
          for (final Map<String, dynamic> row in rows)
            if (_isLive(row['status'])) row,
        ];
        if (live.isEmpty) return null;
        live.sort(
          (Map<String, dynamic> a, Map<String, dynamic> b) =>
              '${b['created_at']}'.compareTo('${a['created_at']}'),
        );
        return _toRide(live.first);
      });
  }

  @override
  Future<Ride> requestRide(RideBookingDraft draft) async {
    final RideTier tier = detectTier(draft.from.asLocation, draft.to.asLocation);
    final String? serviceId = await _serviceTypeId(tier);
    if (serviceId == null) {
      throw StateError('لا توجد خدمة معرّفة على الخادم لهذه الرحلة');
    }
    final String pin = (1000 + DateTime.now().millisecond * 9 % 9000).toString();

    // Load the rider's safety preferences so they can be stored with the request
    // (recorded in the database for audit and later enforcement).
    Map<String, dynamic>? safetyRow;
    if (userId != null) {
      try {
        safetyRow = await client
            .from('user_safety_settings')
            .select()
            .eq('user_id', userId!)
            .maybeSingle();
      } catch (_) {
        safetyRow = null;
      }
    }
    // F8.1: `requests_rider_idempotency_key` (0045) makes a retried insert
    // return the ride that already exists instead of a second one.
    final String guestName = (draft.guestName ?? '').trim();
    final String guestPhone = (draft.guestPhone ?? '').trim().replaceAll(RegExp(r'\D'), '');
    final String idempotencyKey = IdempotencyKey.forBooking(
      draft: draft,
      riderId: userId ?? (guestPhone.isNotEmpty ? guestPhone : 'guest'),
      at: DateTime.now(),
    );
    if (!_guestColumnsChecked) {
      try {
        await client.from('requests').select('guest_name').limit(1);
        _guestColumnsSupported = true;
      } on PostgrestException catch (error) {
        _guestColumnsSupported = error.code != '42703';
      } catch (_) {
        _guestColumnsSupported = true;
      }
      _guestColumnsChecked = true;
    }
    final Map<String, dynamic> payload = <String, dynamic>{
          'rider_id': userId,
          'service_type_id': serviceId,
          'pickup_lat': draft.from.lat,
          'pickup_lng': draft.from.lng,
          'pickup_address': draft.from.label,
          'drop_lat': draft.to.lat,
          'drop_lng': draft.to.lng,
          'drop_address': draft.to.label,
          'stops_json': draft.stops.map((RidePlace p) => p.toMap()).toList(),
          'distance_km': draft.quote.distanceKm,
          // `rider_price` is not sent: the insert trigger writes it from
          // `request_fare`, and a number the client made up has no business
          // travelling with the request. `suggested_price` stays as the
          // informational estimate the screen showed.
          'suggested_price': draft.quote.total,
          'status': 'searching',
          'payment_method': draft.paymentMethod,
          'ride_pin': pin,
          if (safetyRow != null)
            'safety_snapshot': SafetySettings.fromJson(safetyRow).getSnapshot(),
          'tier': tier.dbValue,
          'idempotency_key': idempotencyKey,
          if (_guestColumnsSupported && guestName.isNotEmpty) 'guest_name': guestName,
          if (_guestColumnsSupported && guestPhone.isNotEmpty) 'guest_phone': guestPhone,
          if (draft.notes != null && draft.notes!.trim().isNotEmpty)
            'notes': draft.notes!.trim(),
          if (draft.scheduledAt != null)
            'scheduled_at': draft.scheduledAt!.toUtc().toIso8601String(),
    };
    try {
      if (userId == null) {
        // Guests cannot read `requests`, so the insert cannot hand the row
        // back: `create_guest_request` is the security-definer booking path
        // the record keeps for the signed-out app (20270117, 20270146).
        final dynamic created = await client.rpc(
          'create_guest_request',
          params: <String, dynamic>{'p_payload': payload},
        );
        if (created is! List || created.isEmpty || created.first is! Map) {
          // No Arabic here: the booking screen owns the wording, and the
          // hard-coded-string guard counts every Arabic literal in lib/.
          throw StateError('create_guest_request returned no row');
        }
        return await _toRide(Map<String, dynamic>.from(created.first as Map));
      }
      final Map<String, dynamic> row =
          await client.from('requests').insert(payload).select(_requestColumns).single();
      return await _toRide(Map<String, dynamic>.from(row));
    } on PostgrestException catch (error) {
      if (error.code == '23505' && userId != null) {
        final Map<String, dynamic>? existing = await client
            .from('requests')
            .select(_requestColumns)
            .eq('rider_id', userId!)
            .eq('idempotency_key', idempotencyKey)
            .maybeSingle();
        // Only a live ride may be handed back: a ride the rider cancelled or
        // finished inside the same two-minute window would otherwise make the
        // form reopen the old trip instead of booking a new one.
        if (existing != null && _isLive(existing['status'])) {
          return await _toRide(existing);
        }
        final Map<String, dynamic> retry = await client
            .from('requests')
            .insert(<String, dynamic>{
              ...payload,
              'idempotency_key':
                  '$idempotencyKey-${DateTime.now().microsecondsSinceEpoch}',
            })
            .select(_requestColumns)
            .single();
        return await _toRide(Map<String, dynamic>.from(retry));
      }
      rethrow;
    }
  }

  @override
  Future<void> cancelRide(String rideId, {String? reason}) async {
    if (userId == null) {
      // Guest ride: `cancel_request` is not granted to anon (20270117), so the
      // guest-only door does the work and says whether it happened (20270147).
      // A failure is reported, never swallowed: the screen has to tell the
      // rider that the ride is still live.
      final dynamic cancelled = await client.rpc(
        'cancel_guest_request',
        params: <String, dynamic>{
          'p_request_id': rideId,
          'p_reason': reason ?? '',
        },
      );
      if (cancelled != true) {
        // A refusal is not a failure: the function answered, and the answer was
        // that this ride cannot be cancelled any more. The screen shows a
        // different message for it than for a call that did not go through.
        throw const RideCancelRefused();
      }
      return;
    }
    await client.from('requests').update(<String, dynamic>{
      'status': 'cancelled',
      if (reason != null && reason.isNotEmpty) 'notes': reason,
    }).eq('id', rideId).eq('rider_id', userId!);
  }

  @override
  Future<void> triggerSos(String rideId) async {
    if (userId == null) return;
    await client
        .from('requests')
        .update(<String, dynamic>{'sos_triggered_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', rideId)
        .eq('rider_id', userId!);

    // The admin `emergency_alerts` queue reads this table, so the flag alone
    // left SOS invisible to whoever answers it. One open alert per ride: the
    // button can be pressed twice and the queue must not fill with duplicates.
    // Best-effort — a failed alert insert must not undo the flag above.
    try {
      final Map<String, dynamic>? open = await client
          .from('emergency_alerts')
          .select('id')
          .eq('request_id', rideId)
                     .eq('user_id', userId!)
           .eq('status', 'open')
          // `maybeSingle` throws when two open alerts already exist, which would
          // be swallowed by the catch below and silently skip the alert.
          .limit(1)
          .maybeSingle();
      final Map<String, dynamic>? plan = SosAlertPolicy(hasOpenAlert: open != null)
          .plan(userId: userId!, rideId: rideId);
      if (plan != null) {
        await client.from('emergency_alerts').insert(plan);
      }
    } catch (_) {
      // best-effort: the request flag is the source of truth for the trip
    }
  }

  @override
  Stream<List<RideMessage>> watchMessages(String rideId) => client
      .from('messages')
      .stream(primaryKey: <String>['id'])
      .eq('order_id', rideId)
      .keepOnChannelFailure()
      .map((List<Map<String, dynamic>> rows) {
        final List<RideMessage> list = <RideMessage>[
          for (final Map<String, dynamic> row in rows)
            RideMessage.fromMap(row, myId: userId ?? ''),
        ]..sort((RideMessage a, RideMessage b) => a.createdAt.compareTo(b.createdAt));
        return List<RideMessage>.unmodifiable(list);
      });

  @override
  Future<void> sendMessage(String rideId, String body) async {
    final String text = body.trim();
    if (text.isEmpty) return;
    await client.from('messages').insert(<String, dynamic>{
      'order_id': rideId,
      'sender_id': userId,
      'body': text,
    });
  }

  @override
  Future<void> submitRating(String rideId, RideRatingDraft draft) async {
    await client
        .from('trips')
        .update(<String, dynamic>{'rider_rating': draft.stars})
        .eq('request_id', rideId);
  }

  Future<String?> _serviceTypeId(RideTier tier) async {
    final String code = _serviceCodeByTier[tier] ?? 'inside_city';
    final dynamic match = await client
        .from('service_types')
        .select('id')
        .eq('code', code)
        .maybeSingle();
    if (match is Map && match['id'] != null) return '${match['id']}';
    final dynamic first =
        await client.from('service_types').select('id').limit(1).maybeSingle();
    if (first is Map && first['id'] != null) return '${first['id']}';
    return null;
  }

  Future<Ride> _toRide(Map<String, dynamic> row) async {
    final String id = '${row['id']}';
    // The four transition timestamps live on `trips`, not on `requests`.
    final Map<String, dynamic>? trip = await _tripRow(id);
    final DateTime? arrivedAt = _dateOrNull(trip?['arrived_at']);
    final RideCaptain? captain = await _captainFor(id);
    return Ride(
      id: id,
      status: RideStatusX.fromDb(row['status'], arrived: arrivedAt != null),
      tier: RideTierX.fromDb(row['tier']),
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
      vehicleKey: captain?.vehicleModel ?? '',
      vehicleLabel: captain?.vehicleModel ?? '',
      paymentMethod: '${row['payment_method'] ?? 'cash'}',
      price: _dbl(row['rider_price']),
      captain: captain,
      pin: row['ride_pin'] == null ? null : '${row['ride_pin']}',
      createdAt: _dateOrNull(row['created_at']),
      acceptedAt: _dateOrNull(trip?['accepted_at']),
      arrivedAt: arrivedAt,
      startedAt: _dateOrNull(trip?['started_at']),
      completedAt: _dateOrNull(trip?['completed_at']),
      guestName: '${row['guest_name'] ?? ''}',
      guestPhone: '${row['guest_phone'] ?? ''}',
      femaleOnlyRelaxed: row['female_only_relaxed'] == true,
    );
  }

  /// `trips` row of a ride, cached because the captain lookup needs it too.
  Future<Map<String, dynamic>?> _tripRow(String rideId) async {
    if (_tripCache.containsKey(rideId)) return _tripCache[rideId];
    try {
      final dynamic trip = await client
          .from('trips')
          .select('captain_id, accepted_at, arrived_at, started_at, completed_at')
          .eq('request_id', rideId)
          .maybeSingle();
      final Map<String, dynamic>? map =
          trip is Map ? Map<String, dynamic>.from(trip) : null;
      _tripCache[rideId] = map;
      return map;
    } catch (error, stack) {
      // The trip card renders nothing when this is null. "We could not read it"
      // and "there is no trip" look the same on screen, so the cause is logged.
      AppLogger.instance.error('trip_row_read_failed', error: error, stack: stack);
      return null;
    }
  }

  Future<RideCaptain?> _captainFor(String rideId) async {
    final RideCaptain? cached = _captainCache[rideId];
    if (cached != null) return cached;
    try {
      final Map<String, dynamic>? trip = await _tripRow(rideId);
      if (trip == null || trip['captain_id'] == null) return null;
      final String captainId = '${trip['captain_id']}';
      final dynamic user = await client
          .from('users')
          .select('name, photo_url, rating')
          .eq('id', captainId)
          .maybeSingle();
      final dynamic vehicle = await client
          .from('vehicles')
          .select('model, color, plate, verified')
          .eq('captain_id', captainId)
          .maybeSingle();
      final Map<String, dynamic> userMap =
          user is Map ? Map<String, dynamic>.from(user) : <String, dynamic>{};
      final Map<String, dynamic> vehicleMap =
          vehicle is Map ? Map<String, dynamic>.from(vehicle) : <String, dynamic>{};
      final RideCaptain captain = RideCaptain(
        id: captainId,
        name: '${userMap['name'] ?? 'كابتن'}',
        photoUrl: userMap['photo_url'] == null ? null : '${userMap['photo_url']}',
        rating: _dbl(userMap['rating'], fallback: 5),
        verified: vehicleMap['verified'] == true,
        vehicleModel: '${vehicleMap['model'] ?? ''}',
        vehicleColor: '${vehicleMap['color'] ?? ''}',
        plate: '${vehicleMap['plate'] ?? ''}',
      );
      _captainCache[rideId] = captain;
      return captain;
    } catch (error, stack) {
      AppLogger.instance.error('ride_captain_read_failed', error: error, stack: stack);
      return null;
    }
  }

  static bool _isLive(Object? status) =>
      status == 'searching' || status == 'offered' || status == 'accepted' || status == 'in_progress';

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
