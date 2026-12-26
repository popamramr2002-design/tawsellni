import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/services/location_service.dart';
import '../../../core/utils/json_utils.dart';
import '../../vehicles/data/vehicle_type_cache.dart';
import '../../rider_orders/domain/entities/offer_and_trip.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../wallet/domain/entities/wallet_models.dart';
import '../domain/entities/captain_models.dart';
import '../domain/entities/captain_stats.dart';
import '../domain/entities/pin_verification.dart';
import '../domain/entities/ride_pin_gate.dart';
import '../domain/trip_ledger.dart';
import '../../../core/network/realtime.dart';
import '../../../core/observability/app_logger.dart';
import '../domain/dismissals.dart';

/// Captain-specific operations: feed, online switch, offers, trip progression, levels.
class CaptainRepository {
  CaptainRepository({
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
  static const String _levelColumns = 'id, name, min_trips, max_complaints, commission_discount, sort';
  static const String _violationColumns = 'id, type, note, block_days, created_at';
  static const String _walletColumns = 'balance';
  static const String _userColumns = 'id, name, phone, photo_url, rating';
  static const String _vehicleColumns =
      'id, type, brand, model, plate, color, year, chassis, motor, verified, '
      'is_active, reject_reason, created_at';
  static const String _requestColumns =
      'id, rider_id, service_type_id, variant, pickup_lat, pickup_lng, pickup_address, '
      'drop_lat, drop_lng, drop_address, stops_json, trip_mode, notes, distance_km, '
      'duration_min, suggested_price, rider_price, scheduled_at, status, market_order_id, '
      'created_at, payment_method, tier, safety_snapshot, ride_pin, audio_recording_url, '
      'shared_with, sos_triggered_at, ride_pin_attempts, ride_pin_locked_until, idempotency_key';
  /// `trips.status` (0057) is deliberately *not* listed: selecting it would fail
  /// on a database where the migration has not run yet, while [Trip.fromMap]
  /// already recovers the stage from the four timestamps.
  static const String _tripColumns =
      'id, request_id, captain_id, accepted_at, arrived_at, started_at, completed_at, '
      'final_price, commission_rate, commission_amount, distance_km, duration_min, '
      // `rider_rating` — the customer's star for him — is deliberately absent.
      // A rating is blind: the app never shows it, and since it is not in the
      // payload it cannot be shown by accident either. `captain_rated` is the
      // captain's own half, a boolean: the star he gave lives in `ratings`
      // (20270356), and the record reads his own row from there.
      'captain_rated, cancel_reason, created_at, updated_at';

  /// A trip with the three things a readable record needs: the request (both
  /// addresses, the payment method, the stops, the distance), the service's
  /// name, and the customer.
  ///
  /// The rider is reached **through the request**, not embedded on the trip:
  /// `trips` has exactly one foreign key to `users`, `captain_id`, so an embed
  /// written on the trip row can only ever answer with the captain himself.
  /// `requests.rider_id` is the key that names the customer.
  static const String _tripDetailColumns =
      '$_tripColumns, '
      'request:requests($_requestColumns, service_type:service_types(name), '
      'rider:users(name, phone, rating)), '
      // His own rating of this trip, and only his own: `ratings` is readable by
      // the author, the admin and the reviewer, so this embed can never carry
      // the customer's verdict on him.
      'rating:ratings(stars, status)';
  static const String _captainProfileColumns =
      'user_id, trips_count, complaints_count, experience_years, active, docs_verified, '
      'blocked_until, school_service_enabled';

  /// Demo-only PIN gate state. Static so it survives the repository being
  /// rebuilt (every provider read creates a new instance), which is what makes
  /// the three-attempt lockout observable in the demo build.
  static const String demoPin = '1234';
  static final Map<String, int> _demoPinAttempts = <String, int>{};
  static final Map<String, DateTime> _demoPinLocks = <String, DateTime>{};

  /// The demo stand-in for `requests.ride_pin_verified_at`: the rides whose PIN
  /// was accepted and not yet spent. [verifyRidePin] writes it, the start
  /// action reads it, and a started trip clears it, because the marker is
  /// single use in the database too.
  static final Set<String> _demoPinVerified = <String>{};

  /// Demo-only delivery gate state, one map per fact the database keeps:
  /// `trips.proof_photo_url`, and `delivery_codes.attempts` / `locked_until` /
  /// `verified_at`. Static for the same reason as the PIN maps above: the
  /// repository is rebuilt on every provider read.
  static const String demoDeliveryCode = '2468';
  static final Map<String, String> _demoProofPaths = <String, String>{};
  static final Map<String, int> _demoDeliveryAttempts = <String, int>{};
  static final Map<String, DateTime> _demoDeliveryLocks = <String, DateTime>{};
  static final Map<String, DateTime> _demoDeliveryVerified = <String, DateTime>{};

  /// Test hook: forget every demo PIN attempt, lockout and delivery fact.
  static void resetDemoPinState() {
    _demoPinAttempts.clear();
    _demoPinLocks.clear();
    _demoPinVerified.clear();
    _demoProofPaths.clear();
    _demoDeliveryAttempts.clear();
    _demoDeliveryLocks.clear();
    _demoDeliveryVerified.clear();
  }

  /// Test hook: how many failed attempts the demo gate has counted for a ride.
  /// The Supabase path keeps the same number in `requests.ride_pin_attempts`.
  static int demoPinAttempts(String tripId) => _demoPinAttempts[tripId] ?? 0;

  /// Test hook: whether the demo gate holds an unspent verification.
  static bool demoPinVerified(String tripId) => _demoPinVerified.contains(tripId);

  /// One failed attempt against the demo gate: the count and the lockout are
  /// the three-then-sixty rule `verify_ride_pin` applies, in one place so the
  /// input and the start action cannot disagree about what a failure costs.
  static int _demoPinAttempt(String tripId) {
    final int attempts = (_demoPinAttempts[tripId] ?? 0) + 1;
    _demoPinAttempts[tripId] = attempts;
    if (attempts >= PinVerification.maxAttempts) {
      _demoPinLocks[tripId] = DateTime.now().add(
        const Duration(seconds: PinVerification.lockoutSeconds),
      );
    }
    return attempts;
  }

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

  // ---------- feed ----------
  Future<List<RideRequest>> nearbyRequests({Map<String, Set<String>>? serviceVehicles}) async {
    if (_demo) {
      DemoStore.instance.seedCaptainFeed();
      return DemoStore.instance.requests
          .where((RideRequest r) => r.status.isOpen || r.status == RequestStatus.searching)
          .toList();
    }
    // Distribution gate: a captain who is offline or not approved must never
    // receive requests, even if a stale feed tick is still in flight.
    //
    // Location is NOT part of it any more. This function never filtered by
    // distance — it reads `requests` by status and filters by vehicle type on the
    // client — so requiring coordinates did no work and blocked everything: a
    // captain who had not granted geolocation, or who had sat still for a minute,
    // got an empty board that read «لا توجد طلبات الآن». A gate that filters
    // nothing but hides all the work is a bug, not a safety rule. Coordinates are
    // used where they can honestly help: the distance shown on a card, and the
    // ordering when one is known.
    if (!_demo) {
      try {
        final Map<String, dynamic>? prof = await _db
            .from('captain_profiles')
            .select('active, docs_verified')
            .eq('user_id', _uid)
            .maybeSingle();
        if (prof == null ||
            prof['active'] != true ||
            prof['docs_verified'] != true) {
          return <RideRequest>[];
        }
        // Availability is a live position, not the switch (20270300). A captain
        // the server would not distribute to must not be shown work he cannot
        // accept: the board and the accept have to agree, or the card promises
        // a ride the server then refuses.
        final CaptainAvailabilityState live = await availability();
        if (!live.isAvailable) return <RideRequest>[];
      } catch (_) {
        // Fall through to the normal query on a profile read failure.
      }
    }
    try {
      // The board is a server call, not a plain select: `captain_request_feed`
      // leaves out the services this captain switched off (20270375) and
      // returns the same columns and the same embedded `service_type` the
      // select did, so nothing below this line changes.
      final List<dynamic> rows = await _db.rpc(
        'captain_request_feed',
        params: <String, dynamic>{
          'p_status': <String>['searching', 'offered'],
          'p_limit': 30,
        },
      );
      final String? vehicleType = await _activeVehicleType();
      final List<RideRequest> matching = rows
          .map((dynamic row) => RideRequest.fromMap(Json.map(row)))
          .where((RideRequest request) => _matchesVehicle(request, vehicleType, serviceVehicles))
          .toList();
      return await _withoutDismissed(matching, rows);
    } catch (error) {
      throw AppException.backend(error, code: 'captain_nearby_requests_load');
    }
  }

  /// Drops the requests this captain put away, but only while they are
  /// unchanged: a dismissal records the `requests.updated_at` it dismissed, so a
  /// request the customer edits afterwards (new price, destination or time)
  /// comes back to him as a new offer.
  Future<List<RideRequest>> _withoutDismissed(
    List<RideRequest> matching,
    List<dynamic> rows,
  ) async {
    if (matching.isEmpty) return matching;
    try {
      final List<dynamic> dismissed = await _db
          .from('captain_request_dismissals')
          .select('request_id, request_updated_at');
      if (dismissed.isEmpty) return matching;
      final Map<String, DateTime> dismissedAt = <String, DateTime>{};
      for (final dynamic row in dismissed) {
        final Map<String, dynamic> map = Json.map(row);
        final DateTime? at = DateTime.tryParse('${map['request_updated_at']}');
        if (at != null) dismissedAt['${map['request_id']}'] = at;
      }
      final Map<String, DateTime> updatedAtById = <String, DateTime>{};
      for (final dynamic row in rows) {
        final Map<String, dynamic> map = Json.map(row);
        final DateTime? at = DateTime.tryParse('${map['updated_at']}');
        if (at != null) updatedAtById['${map['id']}'] = at;
      }
      return matching.where((RideRequest request) {
        // The rule is shared with the parcel board (`stillDismissed`), so the two
        // dismissal tables cannot drift apart without a test failing.
        return !stillDismissed(
          dismissedAt: dismissedAt[request.id],
          changedAt: updatedAtById[request.id],
        );
      }).toList();
    } catch (_) {
      // A dismissal read that fails must not hide the whole board.
      return matching;
    }
  }

  /// A complaint about a request, raised before any trip exists. It lands in the
  /// admin's existing `complaints` queue next to that request and never takes the
  /// request off the board.
  Future<void> complainAboutRequest(String requestId, String reason) async {
    if (_demo) return;
    await _db.from('complaints').insert(<String, dynamic>{
      'from_user': _uid,
      'request_id': requestId,
      'subject': 'شكوى على طلب',
      'body': reason,
    });
  }

  /// Hides one request from this captain only. The request stays live for the
  /// rider and for every other captain.
  Future<void> dismissRequest(String requestId) async {
    if (_demo) {
      DemoStore.instance.hideRequest(requestId);
      return;
    }
    await _db.rpc('dismiss_request', params: <String, dynamic>{'p_request_id': requestId});
  }

  /// Live feed for the dashboard (DEBT-022). The first frame is the same query
  /// as [nearbyRequests]; afterwards every change to a searching/offered request
  /// re-runs it, so the list is as fresh as the channel and no screen polls.
  ///
  /// The subscription is a *signal*, not a data source: the rows it carries are
  /// ignored and the server-side query (with its column list, ordering and
  /// limit) is replayed. That keeps one source of truth for the feed and means
  /// a channel that stays quiet costs nothing.
  Stream<List<RideRequest>> watchNearbyRequests({Map<String, Set<String>>? serviceVehicles}) async* {
    yield await nearbyRequests(serviceVehicles: serviceVehicles);
    if (_demo) {
      await for (final _ in DemoStore.instance.requestStream) {
        yield await nearbyRequests(serviceVehicles: serviceVehicles);
      }
      return;
    }
    final Stream<List<Map<String, dynamic>>> changes = _db
        .from('requests')
        .stream(primaryKey: <String>['id'])
        .inFilter('status', <String>['searching', 'offered']);
    // A channel error thrown into this generator would take the whole feed,
    // not one value: the captain would lose every nearby request because the
    // socket's join was refused. The signal is best-effort; the query below it
    // is the data.
    await for (final _ in changes.keepOnChannelFailure()) {
      yield await nearbyRequests(serviceVehicles: serviceVehicles);
    }
  }

  /// Requests already scheduled for a future slot within the next 24h.
  Future<List<RideRequest>> scheduledRequests({Map<String, Set<String>>? serviceVehicles}) async {
    if (_demo) {
      final DateTime now = DateTime.now();
      return <RideRequest>[
        RideRequest(
          id: 'r-sched-1',
          riderId: 'other-3',
          serviceTypeId: 'freight',
          pickup: const GeoPoint(lat: 30.0131, lng: 31.2089, address: 'المهندسين، الجيزة'),
          dropoff: const GeoPoint(lat: 30.0815, lng: 31.2876, address: 'مصر الجديدة، القاهرة'),
          distanceKm: 14.2,
          durationMin: 42,
          suggestedPrice: 240,
          riderPrice: 255,
          scheduledAt: now.add(const Duration(hours: 3)),
          status: RequestStatus.searching,
          createdAt: now.subtract(const Duration(minutes: 12)),
          serviceName: 'شحن ونقل',
          variant: 'نص نقل',
          notes: 'غسالة أوتوماتيك بحاجة لفردين للتحميل',
        ),
      ];
    }
    // Distribution gate (see nearbyRequests).
    try {
      final Map<String, dynamic>? prof = await _db
          .from('captain_profiles')
          .select('active, docs_verified, current_lat, current_lng, location_updated_at')
          .eq('user_id', _uid)
          .maybeSingle();
      if (prof == null || prof['active'] != true || prof['docs_verified'] != true) {
        return <RideRequest>[];
      }
      // Coordinates are not a gate here either: see nearbyRequests. A captain
      // with no position still gets the work he can do.
    } catch (_) {
      // Fall through.
    }
    final String from = DateTime.now().toUtc().toIso8601String();
    final String to = DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String();
    // Same gate as the board: the scheduled half of the feed is not a second
    // door into the services he switched off.
    final List<dynamic> rows = await _db.rpc(
      'captain_request_feed',
      params: <String, dynamic>{
        'p_status': <String>['searching', 'offered'],
        'p_scheduled_from': from,
        'p_scheduled_to': to,
        'p_limit': 50,
      },
    );
    final String? vehicleType = await _activeVehicleType();
    return rows
        .map((dynamic row) => RideRequest.fromMap(Json.map(row)))
        .where((RideRequest request) => _matchesVehicle(request, vehicleType, serviceVehicles))
        .toList();
  }

  /// Only requests for the vehicle chosen for work: a request that names a
  /// vehicle is shown to that vehicle alone, and a request that names none is
  /// everyone's. No active vehicle means the captain has not gone online yet,
  /// so nothing is shown.
  Future<String?> _activeVehicleType() async {
    if (_demo) return null;
    final List<dynamic> rows = await _db
        .from('vehicles')
        .select('type')
        .eq('captain_id', _uid)
        .eq('is_active', true)
        .eq('verified', true)
        .limit(1);
    return rows.isEmpty ? null : Json.str(Json.map(rows.first)['type']);
  }

  bool _matchesVehicle(
    RideRequest request,
    String? vehicleType,
    Map<String, Set<String>>? serviceVehicles,
  ) {
    // A captain with no (active) vehicle must not receive any request; in demo
    // mode a null type means "no filter" so the seeded feed still shows.
    if (vehicleType == null || vehicleType.isEmpty) return _demo;

    // The service-to-vehicles map has not loaded yet. An empty board that fills
    // in a moment is honest; a full board of another vehicle's work is the bug
    // this replaced, so nothing is shown until the answer is in hand.
    if (serviceVehicles == null) return false;

    final Set<String> offered = serviceVehicles[request.serviceTypeId] ?? const <String>{};
    // A service the admin has not tied to any vehicle is not another vehicle's
    // request — a kitchen delivery, or a service added after the mapping — so
    // it stays visible to everyone.
    if (offered.isEmpty) return true;
    return offered.contains(VehicleTypeCache.resolve(vehicleType));
  }

  /// Turns one service on or off for this captain.
  ///
  /// `captain_service_switches` is the row the dispatchers read (20270375), so
  /// this switch now changes what reaches him, not only what he sees. The server
  /// mirrors `school` onto `captain_profiles.school_service_enabled` for the
  /// release in which the profile still selects that column.
  Future<void> setServiceEnabled(String serviceCode, bool enabled) async {
    if (_demo) return;
    try {
      await _db.rpc('set_captain_service', params: <String, dynamic>{
        'p_service': serviceCode,
        'p_enabled': enabled,
      });
    } catch (error) {
      throw AppException.backend(error, code: 'captain_service_switch_update');
    }
  }

  /// Kept for callers that still speak in terms of the school column alone.
  Future<void> setSchoolServiceEnabled(bool enabled) => setServiceEnabled('school', enabled);

  /// The services this captain may switch, in the panel's order, each with his
  /// current state. The settings screen renders this and holds no list of its
  /// own: a code typed in Dart is a second source for a value the panel owns.
  Future<List<CaptainServiceToggle>> myServiceToggles() async {
    if (_demo) {
      return const <CaptainServiceToggle>[
        CaptainServiceToggle(code: 'ride', label: 'توصيل الركاب', enabled: true),
        CaptainServiceToggle(code: 'school', label: 'النقل المدرسي', enabled: false),
      ];
    }
    try {
      final List<dynamic> rows = await _db.rpc('my_captain_services');
      return rows
          .map((dynamic row) => CaptainServiceToggle.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, code: 'captain_service_list_read');
    }
  }

  // ---------- availability ----------
  /// Going available carries the position in the same call.
  ///
  /// His rule (24 Dec): «طول ما الموقع مش مفعل للمستخدم يعتبر غير متاح.» So
  /// availability and a live position are one fact, not two that can disagree:
  /// `set_captain_active` stamps the position it is given and refuses with
  /// LOCATION_MISSING / LOCATION_STALE when there is none. Location off means the
  /// call is not made at all, and the sentence says which one it is instead of a
  /// generic failure.
  Future<void> setActive(bool active) async {
    if (_demo) {
      DemoStore.instance.setActive(active);
      return;
    }
    try {
      if (!active) {
        await _db.rpc('set_captain_active', params: <String, dynamic>{'p_active': false});
        return;
      }
      final GeoPoint point;
      try {
        point = await const LocationService().currentPosition();
      } catch (error, stack) {
        AppLogger.instance.error(
          'captain_go_online_position',
          data: <String, Object?>{'error_type': error.runtimeType.toString()},
          error: error,
          stack: stack,
        );
        throw AppException(
          kArabicStrings['captainLocationOff']!,
          code: 'LOCATION_MISSING',
          cause: error,
        );
      }
      await _db.rpc('set_captain_active', params: <String, dynamic>{
        'p_active': true,
        'p_lat': point.lat,
        'p_lng': point.lng,
      });
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  /// The server's own answer to "am I available right now", and the window it
  /// measured against (`my_captain_availability`, 20270300).
  ///
  /// The app shows this rather than its own switch, so «متاح» cannot mean a flag
  /// the server would not distribute to, and the heartbeat interval comes from
  /// the same answer instead of a second copy of the panel's number.
  Future<CaptainAvailabilityState> availability() async {
    if (_demo) {
      final bool on = DemoStore.instance.captain.active;
      return CaptainAvailabilityState(
        state: on ? 'available' : 'off',
        validitySeconds: 0,
        isOnline: on,
        active: on,
      );
    }
    try {
      final dynamic answer = await _db.rpc('my_captain_availability');
      return CaptainAvailabilityState.fromMap(Json.map(answer));
    } catch (error, stack) {
      throw AppException.from(error, stack: stack, operation: 'captain_availability');
    }
  }

  /// Stamps the captain's current position for distribution (location freshness).
  Future<void> setCaptainLocation(double lat, double lng, bool online) async {
    if (_demo) return;
    try {
      await _db.rpc('captain_set_location', params: <String, dynamic>{
        'p_lat': lat,
        'p_lng': lng,
        'p_online': online,
      });
    } catch (error) {
      throw AppException.backend(error, code: 'captain_location_update');
    }
  }

  /// The captain's wallet balance, for the switch that refuses to take him
  /// online below the floor the panel sets. No wallet row means no money, which
  /// is what the database charges against anyway.
  Future<double> walletBalance() async {
    if (_demo) return DemoStore.instance.balanceFor(_uid);
    try {
      final Map<String, dynamic>? row = await _db
          .from('wallets')
          .select('balance')
          .eq('user_id', _uid)
          .maybeSingle();
      return Json.dbl(row?['balance']);
    } catch (error) {
      throw AppException.backend(error, message: kArabicStrings['captainWalletReadFailed']!);
    }
  }

  /// The rate the money actually charges him, from `my_commission_rate()` — the
  /// function written for the captain's own screen and, until now, called from
  /// nowhere. An admin override lands here, so a captain on 0% no longer reads
  /// 10% on his own trip.
  Future<double?> myCommissionRate() async {
    if (_demo) return null;
    final dynamic value = await _db.rpc('my_commission_rate');
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  Future<CaptainProfile> profile() async {
    if (_demo) return DemoStore.instance.captain;
    try {
      final Map<String, dynamic>? row = await _db
          .from('captain_profiles')
          .select('$_captainProfileColumns, current_lat, current_lng, users($_userColumns), levels($_levelColumns)')
          .eq('user_id', _uid)
          .maybeSingle();
      if (row == null) {
        await _db.from('captain_profiles').insert(<String, dynamic>{'user_id': _uid});
        return CaptainProfile(userId: _uid, name: '');
      }
      // `vehicles.captain_id` references `users`, not `captain_profiles`, so
      // PostgREST cannot embed the vehicles from this row (PGRST200); read them
      // with their own query. The active one is ordered first.
      final List<dynamic> vehicles = await _db
          .from('vehicles')
          .select(_vehicleColumns)
          .eq('captain_id', _uid)
          .order('is_active', ascending: false)
          .order('created_at');
      return CaptainProfile.fromMap(<String, dynamic>{
        ...row,
        'vehicles': vehicles,
      });
    } catch (error) {
      throw AppException.backend(error, code: 'captain_profile_load');
    }
  }

  Future<List<CaptainLevel>> levels() async {
    if (_demo) return DemoStore.instance.levels;
    final List<dynamic> rows = await _db.from('levels').select(_levelColumns).order('sort');
    final List<CaptainLevel> levels = rows.map((dynamic r) => CaptainLevel.fromMap(Json.map(r))).toList();
    return levels.isEmpty ? CaptainLevel.fallback : levels;
  }

  Future<List<Violation>> violations() async {
    if (_demo) return const <Violation>[];
    final List<dynamic> rows = await _db
        .from('violations')
        .select(_violationColumns)
        .eq('captain_id', _uid)
        .order('created_at', ascending: false);
    return rows.map((dynamic row) => Violation.fromMap(Json.map(row))).toList();
  }

  // ---------- offers & trips ----------
  Future<void> submitOffer({
    required String requestId,
    required double price,
    int etaMinutes = 8,
  }) async {
    if (_demo) {
      DemoStore.instance.submitOffer(requestId, price, eta: etaMinutes);
      return;
    }
    try {
      await _db.from('offers').insert(<String, dynamic>{
        'request_id': requestId,
        'captain_id': _uid,
        'price': price,
        'eta_minutes': etaMinutes,
        'status': 'pending',
      });
    } catch (error) {
      throw AppException.backend(error, code: 'captain_offer_submit');
    }
  }

  Future<Trip> acceptRequest(String requestId) async {
    if (_demo) {
      DemoStore.instance.acceptDirect(requestId);
      return DemoStore.instance.trips.first;
    }
    try {
      final dynamic result = await _db.rpc(
        'captain_accept_request',
        params: <String, dynamic>{'p_request_id': requestId},
      );
      return Trip.fromMap(Json.map(result));
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  /// Moves the trip one stage forward. `started` is the one stage the rider's
  /// PIN gates: the action itself reads `ride_pin_verified_at` and refuses to
  /// move the trip without a fresh one, instead of trusting the screen that
  /// opened the input.
  Future<Trip> advanceTrip(String tripId, TripStatus status) async {
    if (status == TripStatus.started) await _requireRidePin(tripId);
    if (_demo) {
      DemoStore.instance.updateTripStatus(tripId, status);
      // Single use, like the database: a started trip has spent the marker.
      if (status == TripStatus.started) _demoPinVerified.remove(tripId);
      return DemoStore.instance.trips.firstWhere((Trip t) => t.id == tripId);
    }
    try {
      final dynamic result = await _db.rpc('advance_trip', params: <String, dynamic>{
        'p_trip_id': tripId,
        'p_status': status.name,
      });
      return Trip.fromMap(Json.map(result));
    } catch (error) {
      throw AppException.backend(error, code: 'captain_trip_status_update');
    }
  }

  /// `attach_trip_proof` records the delivery photo on the trip.
  ///
  /// `advance_trip('delivered')` refuses a trip whose `proof_photo_url` is
  /// empty (PROOF_REQUIRED, 0073), and the RPC only accepts a path under the
  /// caller's own `<uid>/` folder, so one captain cannot attach another's
  /// photo. Its refusals come back as `{ok: false, code}` instead of as a
  /// thrown error; each code becomes its own sentence here, because a captain
  /// who picked the wrong thing needs to know which thing.
  Future<void> attachTripProof(String tripId, String path) async {
    final String trimmed = path.trim();
    if (trimmed.isEmpty) {
      throw const AppException(
        'لم تُرفع صورة التسليم. لا يمكن إتمام الرحلة بدونها.',
        code: 'proof_required',
      );
    }
    if (_demo) {
      _demoProofPaths[tripId] = trimmed;
      return;
    }
    try {
      final dynamic result = await _db.rpc('attach_trip_proof', params: <String, dynamic>{
        'p_trip_id': tripId,
        'p_proof_path': trimmed,
      });
      final Map<String, dynamic> answer = Json.map(result);
      if (answer['ok'] == true) return;
      final String code = '${answer['code'] ?? ''}'.trim();
      throw AppException(
        switch (code) {
          'proof_path_invalid' => 'مسار صورة التسليم غير صالح. أعد التقاط الصورة.',
          'trip_not_started' => 'لا يمكن إرفاق صورة التسليم قبل بدء الرحلة.',
          'forbidden' => 'هذه الرحلة ليست لك.',
          'trip_not_found' => 'الرحلة غير موجودة.',
          'unauthorized' => 'انتهت صلاحية الجلسة. سجّل الدخول من جديد.',
          _ => 'تعذّر تسجيل صورة التسليم على الرحلة.',
        },
        code: code.isEmpty ? 'proof_failed' : code,
        cause: answer,
      );
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.backend(error, code: 'captain_delivery_proof_send');
    }
  }

  /// `verify_delivery_code`: the rider's four digits at the end of the trip.
  ///
  /// The answer has the same shape as [verifyRidePin], so the PIN entry screen
  /// renders both and the counters stay the server's: three wrong attempts lock
  /// the entry for a minute (0075). A code verified more than ten minutes
  /// before the close is refused by `advance_trip`, which is why the close
  /// follows this call immediately.
  Future<PinVerification> verifyDeliveryCode({required String tripId, required String code}) async {
    final String entered = code.trim();
    if (entered.isEmpty) {
      return const PinVerification(ok: false, code: PinCode.wrong, remaining: PinVerification.maxAttempts);
    }

    if (_demo) {
      final DateTime? lockedUntil = _demoDeliveryLocks[tripId];
      if (lockedUntil != null && lockedUntil.isAfter(DateTime.now())) {
        final int seconds = lockedUntil.difference(DateTime.now()).inSeconds + 1;
        return PinVerification(ok: false, code: PinCode.locked, retryAfter: seconds);
      }
      if (lockedUntil != null) {
        // An expired lock gives a clean slate, exactly like the RPC.
        _demoDeliveryLocks.remove(tripId);
        _demoDeliveryAttempts.remove(tripId);
      }
      if (entered == demoDeliveryCode) {
        _demoDeliveryAttempts.remove(tripId);
        _demoDeliveryVerified[tripId] = DateTime.now();
        return const PinVerification(ok: true, code: PinCode.ok, remaining: PinVerification.maxAttempts);
      }
      final int attempts = (_demoDeliveryAttempts[tripId] ?? 0) + 1;
      if (attempts >= PinVerification.maxAttempts) {
        _demoDeliveryAttempts[tripId] = attempts;
        _demoDeliveryLocks[tripId] = DateTime.now().add(
          const Duration(seconds: PinVerification.lockoutSeconds),
        );
        return const PinVerification(
          ok: false,
          code: PinCode.locked,
          retryAfter: PinVerification.lockoutSeconds,
        );
      }
      _demoDeliveryAttempts[tripId] = attempts;
      return PinVerification(
        ok: false,
        code: PinCode.wrong,
        remaining: PinVerification.maxAttempts - attempts,
      );
    }

    try {
      final dynamic result = await _db.rpc(
        'verify_delivery_code',
        params: <String, dynamic>{'p_trip_id': tripId, 'p_code': entered},
      );
      return PinVerification.fromJson(Json.map(result));
    } catch (error) {
      throw AppException.backend(error, code: 'captain_delivery_code_verify');
    }
  }

  Future<Trip> completeTrip(String tripId) async {
    if (_demo) {
      // The demo build mirrors the two gates production enforces before a trip
      // can be delivered, so a screen that skips them fails here instead of
      // looking finished: `advance_trip` raises PROOF_REQUIRED with no photo
      // (0073) and DELIVERY_CODE_NOT_VERIFIED with no code verified in the last
      // ten minutes (0075).
      final String? proof = _demoProofPaths[tripId];
      if (proof == null || proof.trim().isEmpty) {
        throw const AppException(
          'لم تُسجَّل صورة التسليم على هذه الرحلة. أرفق الصورة ثم أتمّ التسليم.',
          code: 'PROOF_REQUIRED',
        );
      }
      final DateTime? verifiedAt = _demoDeliveryVerified[tripId];
      if (verifiedAt == null ||
          DateTime.now().difference(verifiedAt) > const Duration(minutes: 10)) {
        throw const AppException(
          'رمز التسليم غير مُتحقَّق أو انتهت صلاحيته (١٠ دقائق). أدخل الرمز ثم أتمّ التسليم.',
          code: 'DELIVERY_CODE_NOT_VERIFIED',
        );
      }
      // Single use, like the RPC: a second delivery on the same request needs a
      // fresh code.
      _demoDeliveryVerified.remove(tripId);
      DemoStore.instance.updateTripStatus(tripId, TripStatus.delivered);
      return DemoStore.instance.trips.firstWhere((Trip t) => t.id == tripId);
    }
    try {
      // A trip must be delivered before it can be closed: `complete_trip`
      // charges the commission and refuses a trip with no `completed_at`
      // (0003, and explicitly since 0057), while «تم التسليم» used to call it
      // directly — the second half of the accepted → completed break. The
      // advance is idempotent, so a retry after a dropped response is safe.
      await _db.rpc('advance_trip', params: <String, dynamic>{
        'p_trip_id': tripId,
        'p_status': TripStatus.delivered.name,
      });
      final dynamic result = await _db.rpc('complete_trip', params: <String, dynamic>{
        'p_trip_id': tripId,
      });
      return Trip.fromMap(Json.map(result));
    } catch (error) {
      throw AppException.backend(error, code: 'captain_trip_complete');
    }
  }

  Future<void> pushLocation(String tripId, double lat, double lng, {double? accuracy}) async {
    if (_demo) return;
    try {
      // The latest position, for the live map. One row, replaced in place.
      await _db.from('trip_locations').upsert(<String, dynamic>{
        'trip_id': tripId,
        'lat': lat,
        'lng': lng,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // best-effort: a dropped location tick must not interrupt the trip
    }
    try {
      // The trail, for the record (20270311): append-only, one row per pulse.
      // The admin's «what actually happened» figures are summed from these at
      // the moment the trip finishes, so a gap here is a gap in the number —
      // and nothing can fill it later from a row that only kept the last
      // position.
      await _db.from('trip_points').insert(<String, dynamic>{
        'trip_id': tripId,
        'lat': lat,
        'lng': lng,
        'accuracy_m': accuracy,
      });
    } catch (_) {
      // Same rule: a failed trail row never interrupts the ride.
    }
  }

  Future<Trip?> activeTrip() async {
    if (_demo) {
      return DemoStore.instance.trips.where((Trip t) => !t.isFinished).firstOrNull;
    }
    final Map<String, dynamic>? row = await _db
        .from('trips')
        .select(_tripDetailColumns)
        .eq('captain_id', _uid)
        .isFilter('completed_at', null)
        .order('accepted_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : Trip.fromMap(row);
  }

  /// Finished trips, newest first — the archive behind the drawer's «رحلاتي».
  ///
  /// The dashboard shows the live feed; this is what already happened. Both
  /// queries filter by `captain_id`, so RLS returns the caller's rows only.
  Future<List<Trip>> completedTrips({int limit = 50}) async {
    if (_demo) {
      return DemoStore.instance.trips
          .where((Trip t) => t.isFinished)
          .take(limit)
          .toList();
    }
    try {
      final List<dynamic> rows = await _db
          .from('trips')
          .select(_tripDetailColumns)
          .eq('captain_id', _uid)
          .not('completed_at', 'is', null)
          .order('accepted_at', ascending: false)
          .limit(limit);
      return rows.map((dynamic row) => Trip.fromMap(Json.map(row))).toList();
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  /// One trip, read in full — the record behind a card on «مشاويري».
  ///
  /// RLS scopes `trips` to the rider and the captain of that trip, so a captain
  /// asking for someone else's id gets null rather than another person's work.
  Future<Trip?> tripById(String tripId) async {
    if (_demo) {
      return DemoStore.instance.trips
          .where((Trip t) => t.id == tripId)
          .firstOrNull;
    }
    try {
      final Map<String, dynamic>? row = await _db
          .from('trips')
          .select(_tripDetailColumns)
          .eq('id', tripId)
          .maybeSingle();
      return row == null ? null : Trip.fromMap(row);
    } catch (error, stack) {
      throw AppException.from(error, stack: stack);
    }
  }

  /// What the money of one trip actually did, read from `transactions`.
  ///
  /// Not inferred from `trips.commission_amount`: `complete_trip` writes the two
  /// ledger rows, `rider_confirm_delivery` writes neither and leaves the
  /// commission at zero, and only the ledger tells those apart. See
  /// [TripLedger].
  ///
  /// A failed read answers [TripLedger.unread] instead of throwing: the fare and
  /// the commission are already on the trip row, and one unreadable line must
  /// not blank the whole record.
  Future<TripLedger> tripLedger(String tripId) async {
    if (_demo) {
      final Trip? trip = DemoStore.instance.trips
          .where((Trip t) => t.id == tripId)
          .firstOrNull;
      if (trip == null || trip.finalPrice <= 0) return TripLedger.none;
      final double commission = trip.commissionAmount;
      return TripLedger(
        commission: commission > 0 ? commission : null,
        net: trip.finalPrice - commission,
        netMovedBalance: trip.paymentMethod == 'wallet',
      );
    }
    try {
      final List<dynamic> rows = await _db
          .from('transactions')
          .select('type, amount, affects_balance')
          .eq('trip_id', tripId)
          .eq('user_id', _uid);
      double? commission;
      double? net;
      bool moved = false;
      for (final dynamic raw in rows) {
        final Map<String, dynamic> row = Json.map(raw);
        final String type = Json.str(row['type']);
        if (type == 'commission') {
          commission = Json.dbl(row['amount']).abs();
        } else if (type == 'trip_earning') {
          net = Json.dbl(row['amount']);
          moved = row['affects_balance'] == true;
        }
      }
      return TripLedger(commission: commission, net: net, netMovedBalance: moved);
    } catch (_) {
      return TripLedger.unread;
    }
  }

  /// Archived ratings (screen 17: أرشيف التقييمات).
  ///
  /// Since 20270310 the table is not readable by the person it is about, and
  /// this is the only way in: `my_approved_ratings` returns the approved stars
  /// and words and nothing else — no author, no trip, no date. The row the
  /// captain used to read straight from `ratings` carried the trip id, which is
  /// a name, a place and a time in one string.
  Future<List<RatingEntry>> ratings() async {
    if (_demo) {
      return const <RatingEntry>[
        RatingEntry(stars: 5, comment: 'وصل بسرعة وبأمان'),
        RatingEntry(stars: 4, comment: 'محترم لكن تأخر دقائق'),
      ];
    }
    final dynamic reply = await _db.rpc(
      'my_approved_ratings',
      params: <String, dynamic>{'p_limit': 50},
    );
    return (reply is List ? reply : const <dynamic>[])
        .map((dynamic row) => RatingEntry.fromMap(Json.map(row)))
        .toList();
  }

  /// The number at the top of the archive: the average over the newest N
  /// approved ratings, the count it covered, and N. Same row the profile prints.
  Future<RatingSummary> ratingSummary() async {
    if (_demo) {
      return const RatingSummary(rating: 4.7, count: 12, window: 100);
    }
    final dynamic reply = await _db.rpc('my_rating_summary');
    final Map<String, dynamic> row =
        reply is List && reply.isNotEmpty ? Json.map(reply.first) : const <String, dynamic>{};
    return RatingSummary.fromMap(row);
  }

  Future<WalletSummary> earnings() async {
    if (_demo) {
      final double gross = DemoStore.instance.transactions
          .where((WalletTransaction t) =>
              t.type == WalletTransactionType.tripEarning &&
              (t.userId == null || t.userId == DemoStore.captainId))
          .fold<double>(0, (double sum, WalletTransaction t) => sum + t.amount);
      final double commission = DemoStore.instance.transactions
          .where((WalletTransaction t) =>
              t.type == WalletTransactionType.commission &&
              (t.userId == null || t.userId == DemoStore.captainId))
          .fold<double>(0, (double sum, WalletTransaction t) => sum + t.amount.abs());
      return WalletSummary(
        balance: DemoStore.instance.walletBalance,
        monthEarnings: gross,
        monthCommission: commission,
        monthTrips: DemoStore.instance.captain.tripsCount,
      );
    }
    try {
      final dynamic report = await _db.rpc(
        'monthly_report',
        params: <String, dynamic>{'p_user': _uid},
      );
      final Map<String, dynamic> first = report is List && report.isNotEmpty
          ? Json.map(report.first)
          : const <String, dynamic>{};
      final Map<String, dynamic>? wallet = await _db
          .from('wallets')
          .select(_walletColumns)
          .eq('user_id', _uid)
          .maybeSingle();
      return WalletSummary(
        balance: Json.dbl(wallet?['balance']),
        monthEarnings: Json.dbl(first['gross']),
        monthCommission: Json.dbl(first['commission']),
        monthTrips: Json.integer(first['trips']),
      );
    } catch (error) {
      throw AppException.backend(error, code: 'captain_earnings_load');
    }
  }

  // ---------- ride PIN ----------
  /// Checks the rider's four-digit PIN before the trip can start.
  ///
  /// Supabase path: `verify_ride_pin` (0037), which owns the attempt counter and
  /// the 60-second lockout. Demo path: the same three-attempt rule against
  /// [demoPin] (`1234`), kept in static maps so it survives provider rebuilds.
  Future<PinVerification> verifyRidePin({required String tripId, required String pin}) async {
    final String entered = pin.trim();
    if (entered.isEmpty) {
      return const PinVerification(ok: false, code: PinCode.wrong, remaining: PinVerification.maxAttempts);
    }

    if (_demo) {
      final DateTime? lockedUntil = _demoPinLocks[tripId];
      if (lockedUntil != null && lockedUntil.isAfter(DateTime.now())) {
        final int seconds = lockedUntil.difference(DateTime.now()).inSeconds + 1;
        return PinVerification(ok: false, code: PinCode.locked, retryAfter: seconds);
      }
      if (lockedUntil != null) {
        // An expired lock gives a clean slate, exactly like the RPC.
        _demoPinLocks.remove(tripId);
        _demoPinAttempts.remove(tripId);
      }
      if (entered == demoPin) {
        _demoPinAttempts.remove(tripId);
        _demoPinLocks.remove(tripId);
        _demoPinVerified.add(tripId);
        return const PinVerification(ok: true, code: PinCode.ok, remaining: PinVerification.maxAttempts);
      }
      final int attempts = _demoPinAttempt(tripId);
      if (attempts >= PinVerification.maxAttempts) {
        return const PinVerification(
          ok: false,
          code: PinCode.locked,
          retryAfter: PinVerification.lockoutSeconds,
        );
      }
      return PinVerification(
        ok: false,
        code: PinCode.wrong,
        remaining: PinVerification.maxAttempts - attempts,
      );
    }

    try {
      final dynamic result = await _db.rpc(
        'verify_ride_pin',
        params: <String, dynamic>{'p_trip_id': tripId, 'p_pin': entered},
      );
      return PinVerification.fromJson(Json.map(result));
    } catch (error) {
      throw AppException.backend(error, code: 'captain_trip_code_verify');
    }
  }

  /// What the ride row says about its own PIN gate, read from the row rather
  /// than remembered by the screen.
  ///
  /// Returns `null` when the row could not be read (no session, no connection,
  /// a policy that hides it). `null` is not "not verified": it means the client
  /// cannot tell, so the caller must not invent an answer — the screen still
  /// asks for the code, and the database still refuses an unverified start.
  Future<RidePinGate?> ridePinGate(String tripId) async {
    if (_demo) {
      return RidePinGate(
        required: true,
        verifiedAt: _demoPinVerified.contains(tripId) ? DateTime.now() : null,
        requestId: 'demo-$tripId',
      );
    }
    final sb.SupabaseClient? client = _client;
    if (client == null) return null;
    try {
      final dynamic row = await client
          .from('trips')
          .select('request_id, request:requests(ride_pin_verified_at, safety_snapshot)')
          .eq('id', tripId)
          .maybeSingle();
      if (row is! Map) return null;
      final dynamic request = row['request'];
      final Map<String, dynamic> requestRow =
          request is Map ? Map<String, dynamic>.from(request) : <String, dynamic>{};
      final dynamic snapshot = requestRow['safety_snapshot'];
      // A missing snapshot means required, the same reading the SQL takes.
      final bool required = snapshot is Map ? snapshot['require_ride_pin'] != false : true;
      return RidePinGate(
        required: required,
        verifiedAt: Json.dateOrNull(requestRow['ride_pin_verified_at']),
        requestId: '${row['request_id'] ?? ''}',
      );
    } catch (error, stack) {
      // Not fatal: the start action lets the database decide, and the screen
      // still asks for the code. Logged so a policy that hides the row is
      // visible instead of looking like "no verification".
      AppLogger.instance.error('ride_pin_gate_unreadable', error: error, stack: stack);
      return null;
    }
  }

  /// The gate the start action runs before it moves the trip to `started`.
  ///
  /// Throws [AppException] with `PIN_NOT_VERIFIED` when the ride requires the
  /// rider's code and no fresh verification is on the row. A refused start is
  /// also counted, so hammering the button costs attempts exactly like typing
  /// the wrong digits does.
  Future<void> _requireRidePin(String tripId) async {
    if (_demo) {
      if (_demoPinVerified.contains(tripId)) return;
      _demoPinAttempt(tripId);
      throw AppException(
        kArabicStrings['captainRidePinNotVerified']!,
        code: 'PIN_NOT_VERIFIED',
      );
    }

    final RidePinGate? gate = await ridePinGate(tripId);
    if (gate == null) return; // cannot tell: `advance_trip` is the authority
    if (gate.satisfied) return;
    await _countRefusedStart(tripId);
    throw AppException(
      kArabicStrings['captainRidePinNotVerified']!,
      code: 'PIN_NOT_VERIFIED',
    );
  }

  /// Records a start attempt that carried no verification.
  ///
  /// The counter and the lockout live in `requests.ride_pin_attempts` /
  /// `ride_pin_locked_until`, and `verify_ride_pin` is the only writer, so the
  /// attempt is counted by presenting no digits to it: the RPC compares them
  /// with the rider's four, fails, and increments — the same row a mistyped
  /// code would have moved. A ride with no PIN at all answers `no_pin` and is
  /// left alone. The refusal stands even when the write cannot be made, so a
  /// failed counter never turns into a started ride.
  Future<void> _countRefusedStart(String tripId) async {
    try {
      await _db.rpc(
        'verify_ride_pin',
        params: <String, dynamic>{'p_trip_id': tripId, 'p_pin': ''},
      );
    } catch (error, stack) {
      AppLogger.instance.error('ride_pin_attempt_not_counted', error: error, stack: stack);
    }
  }

  // ---------- statistics ----------
  /// Aggregates the captain's own numbers for one window.
  ///
  /// Three reads, all keyed by `captain_id` / `to_user` so RLS returns only the
  /// caller's rows: completed trips, offers created (the acceptance
  /// denominator), and the ratings received.
  Future<CaptainStats> stats(CaptainPeriod period) async {
    final DateTime now = DateTime.now();
    final DateTime from = period.from(now);

    if (_demo) {
      final List<WalletTransaction> mine = DemoStore.instance.transactions
          .where((WalletTransaction t) =>
              t.userId == null || t.userId == DemoStore.captainId)
          .where((WalletTransaction t) => !t.createdAt.isBefore(from))
          .toList();
      final double gross = mine
          .where((WalletTransaction t) => t.type == WalletTransactionType.tripEarning)
          .fold<double>(0, (double sum, WalletTransaction t) => sum + t.amount);
      final double commission = mine
          .where((WalletTransaction t) => t.type == WalletTransactionType.commission)
          .fold<double>(0, (double sum, WalletTransaction t) => sum + t.amount.abs());
      final double km = mine.fold<double>(
        0,
        (double sum, WalletTransaction t) => sum + (t.distanceKm ?? 0),
      );
      final int trips = mine
          .where((WalletTransaction t) => t.type == WalletTransactionType.tripEarning)
          .length;
      final List<DateTime?> starts = mine
          .where((WalletTransaction t) => t.type == WalletTransactionType.tripEarning)
          .map((WalletTransaction t) => t.createdAt)
          .toList();
      final List<WalletTransaction> ratingRows = mine
          .where((WalletTransaction t) => t.type == WalletTransactionType.tripEarning)
          .toList();
      return CaptainStats(
        period: period,
        trips: trips,
        gross: gross,
        commission: commission,
        distanceKm: km,
        acceptanceRate: 0,
        averageRating: ratingRows.isEmpty ? 0 : DemoStore.instance.captain.rating,
        ratingCount: ratingRows.length,
        hourlyTrips: CaptainStats.hourlyFrom(starts),
        recentRatings: const <RatingEntry>[
          RatingEntry(stars: 5, comment: 'وصل بسرعة وبأمان'),
          RatingEntry(stars: 4, comment: 'محترم لكن تأخر دقائق'),
        ],
      );
    }

    try {
      final String fromIso = from.toUtc().toIso8601String();
      final String toIso = now.toUtc().toIso8601String();

      final List<dynamic> tripRows = await _db
          .from('trips')
          .select('final_price, commission_amount, distance_km, started_at, completed_at')
          .eq('captain_id', _uid)
          .gte('completed_at', fromIso)
          .lte('completed_at', toIso);

      double gross = 0;
      double commission = 0;
      double km = 0;
      final List<DateTime?> starts = <DateTime?>[];
      for (final dynamic raw in tripRows) {
        final Map<String, dynamic> row = Json.map(raw);
        gross += Json.dbl(row['final_price']);
        commission += Json.dbl(row['commission_amount']);
        km += Json.dbl(row['distance_km']);
        starts.add(Json.dateOrNull(row['started_at']));
      }

      final List<dynamic> offerRows = await _db
          .from('offers')
          .select('status')
          .eq('captain_id', _uid)
          .gte('created_at', fromIso)
          .limit(1000);
      final int offerCount = offerRows.length;
      final int acceptedCount = offerRows
          .map((dynamic raw) => Json.map(raw))
          .where((Map<String, dynamic> row) => Json.str(row['status']) == 'accepted')
          .length;

      // Approved only, and anonymous — the same read the archive makes. The
      // stats screen used to print a date beside each star, which is a way back
      // to the trip, and the trip is a way back to the person who said it.
      final dynamic ratingReply = await _db.rpc(
        'my_approved_ratings',
        params: <String, dynamic>{'p_limit': 50},
      );
      final List<dynamic> ratingRows =
          ratingReply is List ? ratingReply : const <dynamic>[];
      double starsTotal = 0;
      final List<RatingEntry> entries = <RatingEntry>[];
      for (final dynamic raw in ratingRows) {
        final RatingEntry entry = RatingEntry.fromMap(Json.map(raw));
        starsTotal += entry.stars;
        entries.add(entry);
      }

      return CaptainStats(
        period: period,
        trips: tripRows.length,
        gross: gross,
        commission: commission,
        distanceKm: km,
        acceptanceRate: offerCount == 0 ? 0 : acceptedCount / offerCount,
        averageRating: entries.isEmpty ? 0 : starsTotal / entries.length,
        ratingCount: entries.length,
        hourlyTrips: CaptainStats.hourlyFrom(starts),
        recentRatings: entries.take(5).toList(),
      );
    } catch (error) {
      throw AppException.backend(error, code: 'captain_stats_load');
    }
  }
}
