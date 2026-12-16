import 'dart:async';
import 'dart:math' as math;

import '../../../core/logic/tier_detector.dart';
import '../domain/entities/ride_models.dart';
import 'ride_repository.dart';

/// In-memory ride backend for demo mode (no Supabase credentials) and tests.
///
/// It mirrors the real transitions: a request starts `confirmed`, a captain is
/// assigned, the trip starts, arrives and completes, and the captain sends one
/// greeting message. With [autoAdvance] true the steps run on timers; tests set
/// it to false and call [advance] / [assignCaptain] so nothing depends on the
/// clock.
class DemoRideRepository implements RideRepository {
  DemoRideRepository({
    this.autoAdvance = true,
    this.stepDelay = const Duration(seconds: 4),
  });

  final bool autoAdvance;
  final Duration stepDelay;

  static const List<Governorate> _governorates = <Governorate>[
    Governorate(id: 'g-cairo', name: 'القاهرة', code: 'CAI', lat: 30.0444, lng: 31.2357),
    Governorate(id: 'g-giza', name: 'الجيزة', code: 'GIZ', lat: 30.0131, lng: 31.2089),
    Governorate(id: 'g-alex', name: 'الإسكندرية', code: 'ALX', lat: 31.2001, lng: 29.9187),
    Governorate(id: 'g-dakahlia', name: 'الدقهلية', code: 'DKH', lat: 31.0409, lng: 31.3785),
    Governorate(id: 'g-sharqia', name: 'الشرقية', code: 'SHR', lat: 30.5877, lng: 31.5020),
    Governorate(id: 'g-qalyubia', name: 'القليوبية', code: 'QLY', lat: 30.4659, lng: 31.1850),
    Governorate(id: 'g-assiut', name: 'أسيوط', code: 'AST', lat: 27.1809, lng: 31.1837),
    Governorate(id: 'g-luxor', name: 'الأقصر', code: 'LXR', lat: 25.6872, lng: 32.6396),
    Governorate(id: 'g-aswan', name: 'أسوان', code: 'ASW', lat: 24.0889, lng: 32.8998),
  ];

  static const Map<String, List<Neighborhood>> _areas = <String, List<Neighborhood>>{
    'g-cairo': <Neighborhood>[
      Neighborhood(id: 'n-maadi', governorateId: 'g-cairo', name: 'المعادي', lat: 29.9603, lng: 31.2569),
      Neighborhood(id: 'n-nasr', governorateId: 'g-cairo', name: 'مدينة نصر', lat: 30.0511, lng: 31.3437),
      Neighborhood(id: 'n-heliopolis', governorateId: 'g-cairo', name: 'مصر الجديدة', lat: 30.0918, lng: 31.3236),
      Neighborhood(id: 'n-downtown', governorateId: 'g-cairo', name: 'وسط البلد', lat: 30.0459, lng: 31.2450),
    ],
    'g-giza': <Neighborhood>[
      Neighborhood(id: 'n-dokki', governorateId: 'g-giza', name: 'الدقي', lat: 30.0382, lng: 31.2118),
      Neighborhood(id: 'n-mohandessin', governorateId: 'g-giza', name: 'المهندسين', lat: 30.0561, lng: 31.2001),
      Neighborhood(id: 'n-faisal', governorateId: 'g-giza', name: 'فيصل', lat: 30.0079, lng: 31.1763),
    ],
    'g-alex': <Neighborhood>[
      Neighborhood(id: 'n-sidi-gaber', governorateId: 'g-alex', name: 'سيدي جابر', lat: 31.2192, lng: 29.9432),
      Neighborhood(id: 'n-miami', governorateId: 'g-alex', name: 'ميامي', lat: 31.2693, lng: 29.9917),
    ],
    'g-dakahlia': <Neighborhood>[
      Neighborhood(id: 'n-mansoura', governorateId: 'g-dakahlia', name: 'المنصورة', lat: 31.0409, lng: 31.3785),
      Neighborhood(id: 'n-mit-ghamr', governorateId: 'g-dakahlia', name: 'ميت غمر', lat: 30.7194, lng: 31.2597),
    ],
    'g-sharqia': <Neighborhood>[
      Neighborhood(id: 'n-zagazig', governorateId: 'g-sharqia', name: 'الزقازيق', lat: 30.5877, lng: 31.5020),
    ],
    'g-qalyubia': <Neighborhood>[
      Neighborhood(id: 'n-banha', governorateId: 'g-qalyubia', name: 'بنها', lat: 30.4659, lng: 31.1850),
      Neighborhood(id: 'n-shubra', governorateId: 'g-qalyubia', name: 'شبرا الخيمة', lat: 30.1286, lng: 31.2423),
    ],
    'g-assiut': <Neighborhood>[
      Neighborhood(id: 'n-assiut-city', governorateId: 'g-assiut', name: 'أسيوط', lat: 27.1809, lng: 31.1837),
    ],
    'g-luxor': <Neighborhood>[
      Neighborhood(id: 'n-luxor-city', governorateId: 'g-luxor', name: 'الأقصر', lat: 25.6872, lng: 32.6396),
    ],
    'g-aswan': <Neighborhood>[
      Neighborhood(id: 'n-aswan-city', governorateId: 'g-aswan', name: 'أسوان', lat: 24.0889, lng: 32.8998),
    ],
  };

  final Map<String, Ride> _rides = <String, Ride>{};
  final Map<String, List<RideMessage>> _messages = <String, List<RideMessage>>{};
  final StreamController<Ride?> _rideCtrl = StreamController<Ride?>.broadcast();
  final Map<String, StreamController<List<RideMessage>>> _messageCtrl =
      <String, StreamController<List<RideMessage>>>{};
  final Map<String, List<Timer>> _timers = <String, List<Timer>>{};

  String? _currentId;
  int _sequence = 0;

  @override
  Future<List<Governorate>> governorates() async => _governorates;

  @override
  Future<List<Neighborhood>> neighborhoods(String governorateId) async =>
      _areas[governorateId] ?? const <Neighborhood>[];

  @override
  Stream<Ride?> watchRide(String rideId) async* {
    // Emits `null` once for an unknown id, so a bad deep link shows the empty
    // state instead of a skeleton that never resolves.
    yield _rides[rideId];
    yield* _rideCtrl.stream.where((Ride? ride) => ride?.id == rideId);
  }

  @override
  Stream<Ride?> watchCurrentRide() async* {
    final String? id = _currentId;
    if (id != null && _rides.containsKey(id)) yield _rides[id];
    yield* _rideCtrl.stream.where((Ride? ride) => ride?.id == _currentId);
  }

  @override
  Future<Ride> requestRide(RideBookingDraft draft) async {
    _sequence++;
    final String id = 'demo-ride-$_sequence';
    final String pin = (1000 + math.Random(id.hashCode).nextInt(9000)).toString();
    final Ride ride = Ride(
      id: id,
      from: draft.from,
      to: draft.to,
      stops: draft.stops,
      tier: detectTier(draft.from.asLocation, draft.to.asLocation),
      vehicleKey: draft.vehicleKey,
      vehicleLabel: draft.vehicleLabel,
      paymentMethod: draft.paymentMethod,
      price: draft.quote.total,
      serviceFee: draft.quote.serviceFee,
      pin: pin,
      createdAt: DateTime.now(),
    );
    _rides[id] = ride;
    _currentId = id;
    _emit(ride);
    _schedule(id);
    return ride;
  }

  void _schedule(String rideId) {
    if (!autoAdvance) return;
    _timers[rideId] = <Timer>[
      Timer(stepDelay, () => assignCaptain(rideId)),
      Timer(stepDelay * 2, () => advance(rideId)),
      Timer(stepDelay * 3, () => advance(rideId)),
      Timer(stepDelay * 4, () => advance(rideId)),
    ];
  }

  /// Assigns the demo captain (also the first step after `confirmed`).
  void assignCaptain(String rideId) {
    final Ride? ride = _rides[rideId];
    if (ride == null || !ride.status.isLive) return;
    final Ride next = ride.copyWith(
      status: RideStatus.accepted,
      acceptedAt: DateTime.now(),
      captain: const RideCaptain(
        id: 'demo-captain',
        name: 'كريم عبد التواب',
        rating: 4.9,
        yearsExperience: 4,
        verified: true,
        vehicleModel: 'هيونداي فيرنا',
        vehicleColor: 'فضي',
        plate: 'ف ي ر 233',
        phone: '201098765432',
        lat: 30.0459,
        lng: 31.2490,
      ),
    );
    _put(next);
    _appendMessage(
      rideId,
      RideMessage(
        id: 'msg-$rideId-greeting',
        rideId: rideId,
        body: 'أهلًا بك، أنا في الطريق إليك الآن.',
        createdAt: DateTime.now(),
        senderId: 'demo-captain',
      ),
    );
  }

  /// Moves the ride one step forward (accepted → inProgress → arrived → done).
  void advance(String rideId) {
    final Ride? ride = _rides[rideId];
    if (ride == null || !ride.status.isLive) return;
    final Ride next = switch (ride.status) {
      RideStatus.confirmed => ride.copyWith(
          status: RideStatus.accepted,
          acceptedAt: DateTime.now(),
        ),
      RideStatus.accepted => ride.copyWith(
          status: RideStatus.inProgress,
          startedAt: DateTime.now(),
        ),
      RideStatus.inProgress => ride.copyWith(
          status: RideStatus.arrived,
          arrivedAt: DateTime.now(),
        ),
      RideStatus.arrived => ride.copyWith(
          status: RideStatus.completed,
          completedAt: DateTime.now(),
        ),
      _ => ride,
    };
    if (next.status == RideStatus.accepted && ride.captain == null) {
      assignCaptain(rideId);
      return;
    }
    _put(next);
  }

  @override
  Future<void> cancelRide(String rideId, {String? reason}) async {
    final Ride? ride = _rides[rideId];
    if (ride == null) return;
    _cancelTimers(rideId);
    _put(ride.copyWith(status: RideStatus.cancelled));
    if (_currentId == rideId) _currentId = null;
  }

  @override
  Future<void> triggerSos(String rideId) async {
    final Ride? ride = _rides[rideId];
    if (ride == null) return;
    _emit(ride.copyWith());
  }

  @override
  Stream<List<RideMessage>> watchMessages(String rideId) {
    final StreamController<List<RideMessage>> controller =
        _messageCtrl.putIfAbsent(rideId, () => StreamController<List<RideMessage>>.broadcast());
    return Stream<List<RideMessage>>.multi((StreamController<List<RideMessage>> sink) {
      sink.add(List<RideMessage>.unmodifiable(_messages[rideId] ?? const <RideMessage>[]));
      final StreamSubscription<List<RideMessage>> sub = controller.stream.listen(
        sink.add,
        onError: sink.addError,
        onDone: sink.close,
      );
      sink.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> sendMessage(String rideId, String body) async {
    final String text = body.trim();
    if (text.isEmpty) return;
    _appendMessage(
      rideId,
      RideMessage(
        id: 'msg-$rideId-${DateTime.now().microsecondsSinceEpoch}',
        rideId: rideId,
        body: text,
        createdAt: DateTime.now(),
        senderId: 'demo-rider',
        mine: true,
      ),
    );
  }

  @override
  Future<void> submitRating(String rideId, RideRatingDraft draft) async {
    final Ride? ride = _rides[rideId];
    if (ride == null) return;
    _put(ride.copyWith(ratingSubmitted: true));
  }

  /// Test/demo helper: the ride currently tracked, if any.
  Ride? rideById(String id) => _rides[id];

  void dispose() {
    for (final String id in _timers.keys.toList()) {
      _cancelTimers(id);
    }
    _rideCtrl.close();
    for (final StreamController<List<RideMessage>> c in _messageCtrl.values) {
      c.close();
    }
  }

  void _put(Ride ride) {
    _rides[ride.id] = ride;
    _emit(ride);
  }

  void _emit(Ride ride) {
    if (_rideCtrl.isClosed) return;
    _rideCtrl.add(ride);
  }

  void _cancelTimers(String rideId) {
    for (final Timer timer in _timers.remove(rideId) ?? const <Timer>[]) {
      timer.cancel();
    }
  }

  void _appendMessage(String rideId, RideMessage message) {
    final List<RideMessage> list = _messages.putIfAbsent(rideId, () => <RideMessage>[]);
    list.add(message);
    final StreamController<List<RideMessage>>? controller = _messageCtrl[rideId];
    controller?.add(List<RideMessage>.unmodifiable(list));
  }
}
