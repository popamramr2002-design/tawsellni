import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:uuid/uuid.dart';

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../../market/domain/entities/market_models.dart';
import '../domain/entities/offer_and_trip.dart';
import '../domain/entities/ride_request.dart';
import '../domain/entities/service_type.dart';
import '../domain/pricing_engine.dart';
import '../../../core/network/realtime.dart';

/// Requests, offers, trips and live locations. Rider and captain methods share one
/// repository because they operate on the same aggregates.
class OrdersRepository {
  OrdersRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;
  final Map<String, CaptainInfo> _captainCache = <String, CaptainInfo>{};

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _serviceTypeColumns =
      'id, code, name, icon, base_fare, per_km, per_min, min_fare, scope, sort_order, active, hourly_rate, service_id';
  static const String _requestColumns =
      'id, rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address, '
      'drop_lat, drop_lng, drop_address, stops_json, trip_mode, notes, distance_km, '
      'duration_min, suggested_price, rider_price, scheduled_at, status, market_order_id, '
      'created_at, payment_method, tier, safety_snapshot, ride_pin, audio_recording_url, '
      'shared_with, sos_triggered_at, ride_pin_attempts, ride_pin_locked_until, idempotency_key';
  /// See `CaptainRepository._tripColumns`: `status` belongs to 0057 and is
  /// derived from the timestamps until the migration is everywhere.
  static const String _tripColumns =
      'id, request_id, captain_id, accepted_at, arrived_at, started_at, completed_at, '
      'final_price, commission_rate, commission_amount, distance_km, duration_min, '
      // `captain_rating` — the captain's star for the customer — is absent on
      // purpose: a rating is blind, and the customer never reads it. `rider_rated`
      // is her own half as a boolean, which is all the prompt needs (20270356).
      'rider_rated, cancel_reason, created_at, updated_at';
  static const String _marketOrderColumns =
      'id, user_id, subtotal, delivery_fee, total, request_id, status, created_at, promo_code, discount_amount';
  static const String _marketOrderItemColumns =
      'id, product_id, name_snapshot, qty, unit_price';

  String get _uid {
    final String? id = _userId;
    if (id == null) throw AppException.unauthorized();
    return id;
  }

  sb.SupabaseClient get _db {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  DemoStore get _demoStore => DemoStore.instance;

  // ---------- catalogue ----------
  Future<List<ServiceType>> serviceTypes() async {
    if (_demo) return _demoStore.services;
    try {
      final List<dynamic> rows =
          await _db.from('service_types').select(_serviceTypeColumns).eq('active', true).order('sort_order');

      // `services.active` is the admin show/hide switch. Filter the pricing rows
      // through their parent service so hiding a service hides its vehicles too.
      Set<String>? activeIds;
      Set<String>? activeCodes;
      try {
        final List<dynamic> activeServices =
            await _db.from('services').select('id, code').eq('active', true);
        activeIds = <String>{};
        activeCodes = <String>{};
        for (final dynamic raw in activeServices) {
          if (raw is! Map) continue;
          activeIds.add(Json.str(raw['id']));
          activeCodes.add(Json.str(raw['code']));
        }
      } catch (_) {
        // The services table could not be read: keep the previous behaviour.
      }

      final List<ServiceType> parsed = <ServiceType>[];
      for (final dynamic raw in rows) {
        final Map<String, dynamic> row = Json.map(raw);
        final ServiceType type = ServiceType.fromMap(row);
        if (activeIds != null) {
          final String serviceId = Json.str(row['service_id']);
          final bool linked = serviceId.isNotEmpty ? activeIds.contains(serviceId) : activeCodes!.contains(type.code);
          if (!linked) continue;
        }
        parsed.add(type);
      }
      if (activeIds != null) return parsed;
      return parsed.isEmpty ? ServiceType.fallback : parsed;
    } catch (error) {
      throw AppException.backend(error, code: 'orders_service_types_load');
    }
  }

  /// The server's fare for one trip (migration 0070, `request_fare`).
  ///
  /// This is the same function the insert trigger calls, so the amount charged
  /// before the request exists and the price stored on it are one number. Demo
  /// mode keeps the local [PricingEngine] so the demo store still works offline;
  /// `hourlyRate` is only used there — the database resolves the admin's
  /// per-vehicle rate itself from `app_settings.vehicle_options`.
  Future<double> quoteFare({
    required ServiceType service,
    required double distanceKm,
    required double durationMin,
    TripMode mode = TripMode.oneWay,
    int extraStops = 0,
    String? variant,
    double hourlyRate = 0,
  }) async {
    if (_demo) {
      return const PricingEngine()
          .estimate(
            service: service,
            distanceKm: distanceKm,
            durationMin: durationMin,
            roundTrip: mode == TripMode.roundTrip,
            extraStops: extraStops,
            multiDestination: mode == TripMode.multiStop || extraStops > 0,
            hourlyRate: hourlyRate,
          )
          .suggested;
    }
    try {
      final dynamic result = await _db.rpc(
        'request_fare',
        params: <String, dynamic>{
          'p_service': service.id,
          'p_distance_km': distanceKm,
          'p_duration_min': durationMin,
          'p_trip_mode': mode.apiValue,
          'p_extra_stops': extraStops,
          'p_variant': variant,
        },
      );
      final double price = result is num ? result.toDouble() : double.tryParse('$result') ?? 0;
      if (price > 0) return price;
      throw AppException.backend('empty_quote');
    } catch (error, stack) {
      if (error is AppException) rethrow;
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  // ---------- rider ----------
  Future<RideRequest> createRequest({
    required ServiceType service,
    required GeoPoint pickup,
    GeoPoint? dropoff,
    List<GeoPoint> stops = const <GeoPoint>[],
    TripMode mode = TripMode.oneWay,
    String? notes,
    required double distanceKm,
    required double durationMin,
    double suggestedPrice = 0,
    double riderPrice = 0,
    String? variant,
    DateTime? scheduledAt,
    String? marketOrderId,
    String paymentMethod = 'cash',
  }) async {
    final RideRequest draft = RideRequest(
      id: const Uuid().v4(),
      riderId: _uid,
      serviceTypeId: service.id,
      pickup: pickup,
      dropoff: dropoff,
      stops: stops,
      tripMode: mode,
      notes: notes,
      distanceKm: distanceKm,
      durationMin: durationMin,
      suggestedPrice: suggestedPrice,
      riderPrice: riderPrice,
      scheduledAt: scheduledAt,
      status: RequestStatus.searching,
      variant: variant,
      marketOrderId: marketOrderId,
      paymentMethod: paymentMethod,
      createdAt: DateTime.now(),
      serviceName: service.name,
    );

    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return _demoStore.createRequest(draft);
    }

    try {
      final Map<String, dynamic> row = Json.map(
        await _db.from('requests').insert(draft.toInsert()).select(_requestColumns).single(),
      );
      return RideRequest.fromMap(<String, dynamic>{...row, 'service_type': <String, dynamic>{'name': service.name}});
    } catch (error) {
      throw AppException.backend(error, code: 'orders_create');
    }
  }

  Stream<List<RideRequest>> watchMyRequests() {
    if (_userId == null) return Stream<List<RideRequest>>.value(const <RideRequest>[]);
    if (_demo) {
      return Stream<List<RideRequest>>.multi((StreamController<List<RideRequest>> controller) {
        final List<RideRequest> initial =
            _demoStore.requests.where((RideRequest r) => r.riderId == _uid).toList();
        controller.add(initial);
        final StreamSubscription<List<RideRequest>> sub = _demoStore.requestStream.listen((List<RideRequest> all) {
          controller.add(all.where((RideRequest r) => r.riderId == _uid).toList());
        });
        controller.onCancel = sub.cancel;
      });
    }

    return _db
        .from('requests')
        .stream(primaryKey: <String>['id'])
        .eq('rider_id', _uid)
        .order('created_at')
        .keepOnChannelFailure()
        .map((List<Map<String, dynamic>> rows) =>
            rows.map(RideRequest.fromMap).toList().reversed.toList());
  }

  Future<RideRequest?> requestById(String id) async {
    if (_demo) {
      for (final RideRequest request in _demoStore.requests) {
        if (request.id == id) return request;
      }
      return null;
    }
    final Map<String, dynamic>? row =
        await _db.from('requests').select(_requestColumns).eq('id', id).maybeSingle();
    return row == null ? null : RideRequest.fromMap(row);
  }

  Stream<List<DriverOffer>> watchOffers(String requestId) {
    if (_demo) {
      Stream<List<DriverOffer>> build() async* {
        List<DriverOffer> current() =>
            _demoStore.offers.where((DriverOffer o) => o.requestId == requestId).toList();
        yield current();
        await for (final _ in _demoStore.offerStream) {
          yield current();
        }
      }

      return build();
    }

    return _db
        .from('offers')
        .stream(primaryKey: <String>['id'])
        .eq('request_id', requestId)
        .keepOnChannelFailure()
        .map((List<Map<String, dynamic>> rows) => rows.map(DriverOffer.fromMap).toList());
  }

  Future<Trip> acceptOffer(String offerId) async {
    if (_demo) return _demoStore.acceptOffer(offerId);
    try {
      final dynamic result = await _db.rpc(
        'accept_offer',
        params: <String, dynamic>{'p_offer_id': offerId},
      );
      final Map<String, dynamic> tripRow = Json.map(result);
      return await _decorateTrip(tripRow);
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  Future<void> cancelRequest(String requestId, String reason) async {
    if (_demo) {
      _demoStore.cancelRequest(requestId, reason);
      return;
    }
    try {
      await _db.rpc('cancel_request', params: <String, dynamic>{
        'p_request_id': requestId,
        'p_reason': reason,
      });
    } catch (error) {
      throw AppException.backend(error, code: 'orders_cancel');
    }
  }

  /// Which admin move ended this order, if any: 'reject' reads «مرفوض» and
  /// 'cancel' reads «ملغي». The row state is the same for both — one definition
  /// of a cancelled order — so the word comes from the record.
  Future<String?> moderationOutcome(String requestId) async {
    if (_demo) return null;
    try {
      final dynamic result = await _db.rpc('order_moderation_outcome', params: <String, dynamic>{
        'p_kind': 'ride',
        'p_order_id': requestId,
      });
      return result == null ? null : result.toString();
    } catch (_) {
      return null;
    }
  }

  /// The customer's half of «إرجاع للتعديل»: his own order, once he has changed
  /// what the admin asked him to change, goes back to the status it had before.
  Future<void> resumeOrder(String requestId) async {
    if (_demo) return;
    try {
      await _db.rpc('customer_resume_order', params: <String, dynamic>{
        'p_kind': 'ride',
        'p_order_id': requestId,
      });
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرجاع الطلب للتشغيل.');
    }
  }

  Future<List<Trip>> myTrips({bool finished = false}) async {
    if (_userId == null) return const <Trip>[];
    if (_demo) {
      final List<Trip> list = _demoStore.trips
          .where((Trip t) =>
              finished ? t.isFinished : !t.isFinished)
          .toList();
      return list;
    }
    try {
      // RLS already scopes trips to the current rider / captain.
      final List<dynamic> rows = await _db
          .from('trips')
          .select('$_tripColumns, request:requests($_requestColumns, service_type:service_types(name))')
          .order('accepted_at', ascending: false);
      final List<Trip> trips = <Trip>[];
      for (final dynamic row in rows) {
        trips.add(await _decorateTrip(Json.map(row)));
      }
      return trips
          .where((Trip t) => finished ? t.isFinished : !t.isFinished)
          .toList();
    } catch (error) {
      throw AppException.backend(error, code: 'orders_trips_load');
    }
  }

  Future<Trip?> tripForRequest(String requestId) async {
    if (_demo) {
      for (final Trip trip in _demoStore.trips) {
        if (trip.requestId == requestId) return trip;
      }
      return null;
    }
    final Map<String, dynamic>? row = await _db
        .from('trips')
        .select('$_tripColumns, request:requests($_requestColumns, service_type:service_types(name))')
        .eq('request_id', requestId)
        .maybeSingle();
    return row == null ? null : _decorateTrip(row);
  }

  /// The trip on a request, for a receipt opened a week later.
  ///
  /// It resolves the id first and then reads the trip through [watchTrip], the
  /// same read the tracking screen uses. Two queries with two column lists for
  /// one trip is how a receipt and a tracking screen start disagreeing about the
  /// fare.
  Future<Trip?> tripForRequest(String requestId) async {
    if (_demoStore != null) {
      for (final Trip trip in _demoStore.trips) {
        if (trip.requestId == requestId) return trip;
      }
      return null;
    }
    final Map<String, dynamic>? row = await _db
        .from('trips')
        .select('id')
        .eq('request_id', requestId)
        .maybeSingle();
    final String? id = row?['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return watchTrip(id).first;
  }

  Stream<Trip?> watchTrip(String tripId) {
    if (_demo) {
      Stream<Trip?> build() async* {
        yield _demoStore.trips.where((Trip t) => t.id == tripId).firstOrNull;
        await for (final Trip? trip in _demoStore.tripStream) {
          if (trip != null && trip.id == tripId) yield trip;
        }
      }

      return build();
    }

    return _db
        .from('trips')
        .stream(primaryKey: <String>['id'])
        .eq('id', tripId)
        .keepOnChannelFailure()
        .asyncMap((List<Map<String, dynamic>> rows) async {
          if (rows.isEmpty) return null;
          return _decorateTrip(rows.first);
        });
  }

  Stream<({double lat, double lng})> watchCaptainLocation(String tripId) {
    if (_demo) return _demoStore.captainLocationStream;
    return _db
        .from('trip_locations')
        .stream(primaryKey: <String>['trip_id'])
        .eq('trip_id', tripId)
        .keepOnChannelFailure()
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return (lat: 0.0, lng: 0.0);
          final Map<String, dynamic> row = rows.first;
          return (lat: Json.dbl(row['lat']), lng: Json.dbl(row['lng']));
        });
  }

  /// Rider confirms hand-over when the captain has not closed the trip.
  Future<void> confirmReceipt(String tripId) async {
    if (_demo) {
      _demoStore.updateTripStatus(tripId, TripStatus.delivered);
      return;
    }
    try {
      await _db.rpc('rider_confirm_delivery', params: <String, dynamic>{'p_trip_id': tripId});
    } catch (error) {
      throw AppException.backend(error, code: 'orders_receipt_confirm');
    }
  }

  Future<void> rateTrip({
    required String tripId,
    required int stars,
    String? comment,
  }) async {
    if (_demo) {
      _demoStore.rateTrip(tripId, stars, comment);
      return;
    }
    try {
      await _db.rpc('rate_trip', params: <String, dynamic>{
        'p_trip_id': tripId,
        'p_stars': stars,
        'p_comment': comment,
      });
    } catch (error) {
      throw AppException.backend(error, code: 'orders_rate_submit');
    }
  }

  Future<MarketOrder?> marketOrderForRequest(String requestId) async {
    if (_demo) {
      return _demoStore.marketOrders
          .where((MarketOrder o) => o.requestId == requestId)
          .firstOrNull;
    }
    final Map<String, dynamic>? row = await _db
        .from('market_orders')
        .select('$_marketOrderColumns, market_order_items($_marketOrderItemColumns)')
        .eq('request_id', requestId)
        .maybeSingle();
    return row == null ? null : MarketOrder.fromMap(row);
  }

  Future<Trip> _decorateTrip(Map<String, dynamic> row) async {
    final Map<String, dynamic> data = Map<String, dynamic>.of(row);
    final String captainId = Json.str(row['captain_id']);
    if (!_captainCache.containsKey(captainId) && captainId.isNotEmpty) {
      try {
        final Map<String, dynamic> captain = Json.map(await _db
            .from('users')
            .select('id, name, phone, photo_url, rating, vehicles(brand, model, plate), captain_profiles(trips_count)')
            .eq('id', captainId)
            .maybeSingle());
        if (captain.isNotEmpty) {
          final List<Map<String, dynamic>> vehicles = Json.maps(captain['vehicles']);
          _captainCache[captainId] = CaptainInfo.fromMap(<String, dynamic>{
            ...captain,
            'trips_count': Json.integer(Json.map(captain['captain_profiles'])['trips_count']),
            'vehicle_label': vehicles.isEmpty
                ? null
                : '${Json.str(vehicles.first['brand'])} ${Json.str(vehicles.first['model'])}',
            'plate': vehicles.isEmpty ? null : vehicles.first['plate'],
          });
        }
      } catch (_) {
        // RLS may hide the captain until the trip exists; retry on the next event.
      }
    }
    final CaptainInfo? info = _captainCache[captainId];
    if (info != null) {
      data['captain'] = <String, dynamic>{
        'id': info.id,
        'name': info.name,
        'phone': info.phone,
        'photo_url': info.photoUrl,
        'rating': info.rating,
        'trips_count': info.trips,
        'vehicle_label': info.vehicleLabel,
        'plate': info.plate,
      };
    }
    return Trip.fromMap(data);
  }
}
