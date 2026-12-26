import 'dart:async';

import '../../../core/logic/tier_detector.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import 'shipment_repository.dart';
import '../../captain/domain/dismissals.dart';

/// In-memory freight backend for demo mode and tests.
///
/// Two shipments are seeded exactly as the spec asks: one `intra` parcel still
/// `pending`, one `inter` freight already `in_transit` with a carrier. Tests
/// drive [advance] themselves, so nothing depends on the clock.
class DemoShipmentRepository implements ShipmentRepository {
  DemoShipmentRepository() {
    _seed();
  }

  final Map<String, Shipment> _shipments = <String, Shipment>{};

  /// Parcels this captain put away. Demo-only state, kept on the repository
  /// so the gesture survives a screen rebuild, the way the row would.
  final Set<String> _dismissed = <String>{};
  final StreamController<Shipment> _controller = StreamController<Shipment>.broadcast();

  String? _currentId;
  int _sequence = 0;

  /// The three `app_settings` values migration 0054 introduces, mirrored here so
  /// demo mode behaves like `captain_accept_shipment`, `captain_pay_shipment`,
  /// `captain_collect_cod` and `check_shipment_payment_deadlines` instead of
  /// hardcoding them. A test (or a demo operator) sets them the way the admin
  /// page writes the rows.
  double walletBalance = 500;
  double platformFeePercent = 15;
  int graceMinutes = 30;
  int autoAssignDeadlineMinutes = 5;

  static RidePlace get _maadi => const RidePlace(
        label: 'المعادي، القاهرة',
        lat: 29.9603,
        lng: 31.2569,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-maadi',
      );

  static RidePlace get _maadiStreet => const RidePlace(
        label: 'شارع 9، المعادي',
        lat: 29.9580,
        lng: 31.2600,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-maadi',
      );

  static RidePlace get _nasrCity => const RidePlace(
        label: 'مدينة نصر، القاهرة',
        lat: 30.0511,
        lng: 31.3437,
        governorateId: 'g-cairo',
        governorateName: 'القاهرة',
        neighborhoodId: 'n-asr',
      );

  static const ShipmentCarrier demoCarrier = ShipmentCarrier(
    id: 'demo-carrier',
    name: 'محمود السيد',
    rating: 4.8,
    vehicleModel: 'إيسوزو نصف نقل',
    plate: 'ط ر 512',
    phone: '201011223344',
    lat: 30.0511,
    lng: 31.3437,
  );

  void _seed() {
    final DateTime now = DateTime.now();
    final Shipment intra = Shipment(
      id: 'demo-ship-intra-1',
      status: ShipmentStatus.pending,
      tier: RideTier.intra,
      size: ShipmentSize.small,
      from: _maadi,
      to: _maadiStreet,
      vehicleKey: 'bike',
      vehicleLabel: 'دراجة',
      paymentMethod: 'cash',
      // A wallet parcel: the captain settles it from their balance, which is what
      // `awaitsWalletPayment` and the grace banner key off.
      paymentChannel: ShipmentPaymentChannel.wallet,
      price: 68,
      serviceFee: 5,
      addOnKeys: const <String>['insurance', 'proof'],
      transitions: <ShipmentStatus, DateTime>{ShipmentStatus.pending: now.subtract(const Duration(minutes: 4))},
      createdAt: now.subtract(const Duration(minutes: 4)),
    );
    final Shipment inter = Shipment(
      id: 'demo-ship-inter-1',
      status: ShipmentStatus.inTransit,
      tier: RideTier.inter,
      size: ShipmentSize.medium,
      from: _maadi,
      to: _nasrCity,
      vehicleKey: 'half_ton',
      vehicleLabel: 'نصف نقل',
      paymentMethod: 'wallet',
      paymentChannel: ShipmentPaymentChannel.wallet,
      price: 240,
      serviceFee: 5,
      addOnKeys: const <String>['insurance', 'proof', 'cod'],
      carrier: demoCarrier,
      transitions: <ShipmentStatus, DateTime>{
        ShipmentStatus.pending: now.subtract(const Duration(minutes: 95)),
        ShipmentStatus.pickedUp: now.subtract(const Duration(minutes: 80)),
        ShipmentStatus.inTransit: now.subtract(const Duration(minutes: 45)),
      },
      createdAt: now.subtract(const Duration(minutes: 95)),
    );
    _shipments[intra.id] = intra;
    _shipments[inter.id] = inter;
    _currentId = intra.id;
  }

  @override
  Stream<Shipment?> watchShipment(String shipmentId) async* {
    // Emits `null` once for an unknown id, so a bad deep link shows the empty
    // state instead of a skeleton that never resolves.
    final Shipment? first = _shipments[shipmentId];
    yield first;
    if (first == null) return;
    yield* _controller.stream.where((Shipment shipment) => shipment.id == shipmentId);
  }

  @override
  Stream<Shipment?> watchCurrentShipment() async* {
    // Always emits the current shipment (or `null` when nothing is live), and
    // re-emits after every change, so a cancel resolves to `null` instead of a
    // stream that never answers.
    Shipment? current() {
      final String? id = _currentId;
      return id == null ? null : _shipments[id];
    }

    yield current();
    yield* _controller.stream.map((Shipment _) => current());
  }

  @override
  Future<Shipment> createShipment(ShipmentBookingDraft draft) async {
    _sequence++;
    final String id = 'demo-ship-$_sequence';
    final Shipment shipment = Shipment(
      id: id,
      status: ShipmentStatus.pending,
      tier: draft.tier,
      size: draft.size,
      from: draft.from,
      to: draft.to,
      stops: draft.stops,
      vehicleKey: draft.vehicleKey,
      vehicleLabel: draft.vehicleLabel,
      paymentMethod: draft.paymentMethod,
      price: draft.quote.total,
      declaredValue: draft.declaredValue,
      serviceFee: draft.quote.serviceFee,
      addOnKeys: <String>[...draft.addOnKeys],
      scheduledAt: draft.scheduledAt,
      senderName: draft.senderName,
      senderPhone: draft.senderPhone,
      recipientName: draft.recipientName,
      recipientPhone: draft.recipientPhone,
      building: draft.building,
      apartment: draft.apartment,
      floor: draft.floor,
      deliveryNotes: draft.deliveryNotes,
      paymentChannel: draft.paymentChannel,
      paymentStatus: draft.paymentChannel == ShipmentPaymentChannel.cod
          ? ShipmentPaymentStatus.codToCarrier
          : ShipmentPaymentStatus.pending,
      codAmount: draft.paymentChannel == ShipmentPaymentChannel.cod
          ? draft.quote.total
          : null,
      transitions: <ShipmentStatus, DateTime>{ShipmentStatus.pending: DateTime.now()},
      createdAt: DateTime.now(),
    );
    _currentId = id;
    _put(shipment);
    return shipment;
  }

  @override
  Future<void> cancelShipment(String shipmentId, {String? reason}) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null) return;
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)
          ..[ShipmentStatus.cancelled] = DateTime.now();
    _put(shipment.copyWith(
      status: ShipmentStatus.cancelled,
      transitions: transitions,
      notes: reason ?? shipment.notes,
    ));
    if (_currentId == shipmentId) _currentId = null;
  }

  @override
  Stream<List<Shipment>> watchAvailableShipments() async* {
    List<Shipment> open() => <Shipment>[
          for (final Shipment shipment in _shipments.values)
            if (shipment.status == ShipmentStatus.pending &&
                shipment.carrierId.isEmpty &&
                !_dismissed.contains(shipment.id))
              shipment,
        ];

    yield open();
    yield* _controller.stream.map((Shipment _) => open());
  }

  @override
  Stream<List<Shipment>> watchMyShipments() async* {
    List<Shipment> mine() => <Shipment>[
          for (final Shipment shipment in _shipments.values)
            if (shipment.carrierId.isNotEmpty && shipment.status.isLive) shipment,
        ];

    yield mine();
    yield* _controller.stream.map((Shipment _) => mine());
  }

  @override
  Stream<List<Shipment>> watchSentShipments() async* {
    // Demo shipments carry no sender id, so the demo book is the sender's book.
    List<Shipment> all() => <Shipment>[..._shipments.values]
      ..sort((Shipment a, Shipment b) =>
          (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));

    yield all();
    yield* _controller.stream.map((Shipment _) => all());
  }

  @override
  Future<void> dismissShipment(
    String shipmentId, {
    DismissalSource source = DismissalSource.putAway,
  }) async {
    // The demo feed is generated, not stored: hiding the row for the session
    // is the whole of what a demo can promise.
    if (source == DismissalSource.refused) return;
    _dismissed.add(shipmentId);
  }

  @override
  Future<void> undismissShipment(String shipmentId) async {
    _dismissed.remove(shipmentId);
  }

  @override
  Future<ShipmentActionOutcome> acceptShipment(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null ||
        shipment.status != ShipmentStatus.pending ||
        shipment.carrierId.isNotEmpty) {
      return const ShipmentActionOutcome(
        error: 'shipment_not_available',
        message: 'الشحنة غير متاحة أو تم إسنادها بالفعل',
      );
    }
    final bool cod = shipment.paymentChannel == ShipmentPaymentChannel.cod;
    final DateTime now = DateTime.now();
    // A wallet parcel is settled from the captain's balance at acceptance. When
    // the balance does not cover it the parcel is still assigned, but it carries
    // a payment deadline instead of a receipt — exactly what 0054 does and what
    // the grace-period banner is built for.
    final bool covered = !cod && walletBalance >= shipment.price;
    final ShipmentPaymentStatus status = cod
        ? ShipmentPaymentStatus.codToCarrier
        : covered
            ? ShipmentPaymentStatus.paidToPlatform
            : ShipmentPaymentStatus.pending;
    if (covered) walletBalance = ((walletBalance - shipment.price) * 100).round() / 100;
    final Shipment assigned = shipment.copyWith(
      status: ShipmentStatus.assigned,
      carrierId: demoCarrier.id,
      carrier: demoCarrier,
      assignedAt: now,
      paymentStatus: status,
      paymentDeadline:
          status == ShipmentPaymentStatus.pending ? now.add(Duration(minutes: graceMinutes)) : null,
      codAmount: cod ? shipment.collectOnDelivery : null,
    );
    _put(assigned);
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: assigned.paymentStatus,
      walletBalance: walletBalance,
      amountDue: status == ShipmentPaymentStatus.pending ? shipment.price : 0,
      codAmount: cod ? assigned.collectOnDelivery : null,
    );
  }

  @override
  @override
  Future<List<ShipmentReturnReason>> returnReasons() async =>
      const <ShipmentReturnReason>[
        ShipmentReturnReason(code: 'address_wrong', label: 'العنوان غلط أو مش موجود', fault: 'outside'),
        ShipmentReturnReason(code: 'recipient_unreachable', label: 'المستلم مش بيرد أو رفض الاستلام', fault: 'outside'),
        ShipmentReturnReason(code: 'sender_cancelled', label: 'الراسل طلب إلغاء الشحنة', fault: 'outside'),
        ShipmentReturnReason(code: 'parcel_damaged', label: 'الطرد اتضرر قبل الاستلام', fault: 'outside'),
        ShipmentReturnReason(code: 'vehicle_breakdown', label: 'عطل في المركبة', fault: 'outside'),
        ShipmentReturnReason(code: 'courier_apology', label: 'ظرف شخصي طارئ', fault: 'courier'),
        ShipmentReturnReason(code: 'courier_changed_mind', label: 'المندوب غيّر رأيه', fault: 'courier'),
        ShipmentReturnReason(code: 'courier_late', label: 'المندوب اتأخر عن الموعد', fault: 'courier'),
      ];

  Future<ShipmentActionOutcome> cancelAsCourier(
    String shipmentId, {
    String route = 'return',
    String? reason,
  }) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || shipment.carrierId.isEmpty) {
      return const ShipmentActionOutcome(error: 'not_yours');
    }
    if (shipment.status == ShipmentStatus.delivered ||
        shipment.status == ShipmentStatus.cancelled) {
      return const ShipmentActionOutcome(error: 'shipment_closed');
    }
    if (shipment.isReturning) {
      return const ShipmentActionOutcome(error: 'return_already_open');
    }
    final bool paid = shipment.paymentStatus == ShipmentPaymentStatus.paidToPlatform &&
        shipment.paymentChannel == ShipmentPaymentChannel.wallet;
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions);

    // Case 1: not in his hands yet — straight back to the pool, refunded if he
    // had already paid (mirrors 20270164).
    if (shipment.awaitsPickup) {
      if (paid) {
        walletBalance = ((walletBalance + shipment.price) * 100).round() / 100;
      }
      transitions[ShipmentStatus.pending] = DateTime.now();
      _put(shipment.copyWith(
        status: ShipmentStatus.pending,
        carrierId: '',
        assignedAt: null,
        transitions: transitions,
        paymentStatus: paid ? ShipmentPaymentStatus.pending : shipment.paymentStatus,
        paymentChannel: paid ? null : shipment.paymentChannel,
        paymentDeadline: null,
      ));
      return ShipmentActionOutcome(
        ok: true,
        mode: 'released',
        paymentStatus: paid ? ShipmentPaymentStatus.pending : shipment.paymentStatus,
        walletBalance: walletBalance,
        refunded: paid ? shipment.price : 0,
      );
    }

    // «ألغى وتحمّل القيمة»: the order closes and he bears the value — no refund
    // if he paid, and the value is taken if he did not.
    if (route == 'bear') {
      if (!paid) {
        walletBalance = ((walletBalance - shipment.price) * 100).round() / 100;
      }
      _put(shipment.copyWith(
        status: ShipmentStatus.cancelled,
        transitions: transitions,
        notes: reason ?? 'cancelled_after_pickup',
      ));
      return ShipmentActionOutcome(
        ok: true,
        mode: 'charged',
        charged: paid ? 0 : shipment.price,
        walletBalance: walletBalance,
      );
    }

    // Case 2: in his hands and paid — a return the sender confirms. The money
    // waits for the sender's confirmation, exactly as the function does.
    if (paid) {
      _put(shipment.copyWith(
        status: ShipmentStatus.returning,
        transitions: transitions,
        notes: reason ?? 'return_to_sender',
      ));
      return const ShipmentActionOutcome(ok: true, mode: 'return', refunded: 0);
    }

    // Case 3: in his hands and unpaid — closes, and he owes the value.
    walletBalance = ((walletBalance - shipment.price) * 100).round() / 100;
    _put(shipment.copyWith(
      status: ShipmentStatus.cancelled,
      transitions: transitions,
      notes: reason ?? 'closed_after_pickup',
    ));
    return ShipmentActionOutcome(
      ok: true,
      mode: 'charged',
      charged: shipment.price,
      walletBalance: walletBalance,
    );
  }

  @override
  Future<ShipmentActionOutcome> confirmReturn(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null) {
      return const ShipmentActionOutcome(error: 'not_yours');
    }
    if (!shipment.isReturning) {
      return const ShipmentActionOutcome(error: 'not_returning');
    }
    final bool paid = shipment.paymentStatus == ShipmentPaymentStatus.paidToPlatform &&
        shipment.paymentChannel == ShipmentPaymentChannel.wallet;
    if (paid) {
      walletBalance = ((walletBalance + shipment.price) * 100).round() / 100;
    }
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)
          ..[ShipmentStatus.pending] = DateTime.now();
    _put(shipment.copyWith(
      status: ShipmentStatus.pending,
      carrierId: '',
      assignedAt: null,
      transitions: transitions,
      paymentStatus: ShipmentPaymentStatus.pending,
      paymentChannel: null,
      paymentDeadline: null,
    ));
    return ShipmentActionOutcome(
      ok: true,
      mode: 'released',
      paymentStatus: ShipmentPaymentStatus.pending,
      walletBalance: walletBalance,
      refunded: paid ? shipment.price : 0,
    );
  }

  @override
  Future<ShipmentActionOutcome> pickupShipment(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || shipment.carrierId.isEmpty) {
      return const ShipmentActionOutcome(
        error: 'not_yours',
        message: 'الشحنة غير مُسندة إليك',
      );
    }
    if (shipment.status == ShipmentStatus.delivered ||
        shipment.status == ShipmentStatus.cancelled) {
      return const ShipmentActionOutcome(error: 'shipment_closed');
    }
    if (shipment.status == ShipmentStatus.pickedUp) {
      return const ShipmentActionOutcome(ok: true, paymentStatus: null);
    }
    final DateTime now = DateTime.now();
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)
          ..[ShipmentStatus.pickedUp] = now;
    final Shipment picked = shipment.copyWith(
      status: ShipmentStatus.pickedUp,
      transitions: transitions,
    );
    _put(picked);
    return const ShipmentActionOutcome(ok: true);
  }

  @override
  Future<ShipmentActionOutcome> markInTransit(String shipmentId) =>
      _advanceStage(shipmentId, from: ShipmentStatus.pickedUp, to: ShipmentStatus.inTransit);

  @override
  Future<ShipmentActionOutcome> markOutForDelivery(String shipmentId) =>
      _advanceStage(shipmentId, from: ShipmentStatus.inTransit, to: ShipmentStatus.outForDelivery);

  /// The two middle stages share one path: same ownership check, same closed
  /// check, same "already there is a success", same single-step guard. Two
  /// copies of this would drift the day one of them gained a rule.
  Future<ShipmentActionOutcome> _advanceStage(
    String shipmentId, {
    required ShipmentStatus from,
    required ShipmentStatus to,
  }) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || shipment.carrierId.isEmpty) {
      return const ShipmentActionOutcome(error: 'not_yours');
    }
    if (shipment.status == ShipmentStatus.delivered ||
        shipment.status == ShipmentStatus.cancelled) {
      return const ShipmentActionOutcome(error: 'shipment_closed');
    }
    if (shipment.status == to) {
      return const ShipmentActionOutcome(ok: true);
    }
    if (shipment.status != from) {
      return ShipmentActionOutcome(error: 'invalid_status', message: from.name);
    }
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)..[to] = DateTime.now();
    _put(shipment.copyWith(status: to, transitions: transitions));
    return const ShipmentActionOutcome(ok: true);
  }

  @override
  Future<ShipmentActionOutcome> payShipment(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null ||
        shipment.carrierId.isEmpty ||
        shipment.paymentStatus != ShipmentPaymentStatus.pending) {
      return const ShipmentActionOutcome(error: 'not_found_or_paid');
    }
    if (walletBalance < shipment.price) {
      // No message on purpose: the UI maps the error code, so the demo layer
      // stays free of new hard-coded Arabic (i18n_hardcoded_guard_test).
      return ShipmentActionOutcome(
        error: 'insufficient_balance',
        walletBalance: walletBalance,
        amountDue: shipment.price,
      );
    }
    walletBalance = ((walletBalance - shipment.price) * 100).round() / 100;
    final Shipment paid = shipment.copyWith(
      paymentStatus: ShipmentPaymentStatus.paidToPlatform,
      paymentChannel: ShipmentPaymentChannel.wallet,
      paymentDeadline: null,
    );
    _put(paid);
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: paid.paymentStatus,
      walletBalance: walletBalance,
    );
  }

  @override
  Future<ShipmentActionOutcome> deliverShipment(String shipmentId, {String? proofPhotoUrl}) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || shipment.carrierId.isEmpty) {
      return const ShipmentActionOutcome(error: 'not_yours');
    }
    if (shipment.status == ShipmentStatus.delivered || shipment.status == ShipmentStatus.cancelled) {
      return const ShipmentActionOutcome(error: 'shipment_closed');
    }
    if (shipment.paymentStatus == ShipmentPaymentStatus.codToCarrier) {
      return const ShipmentActionOutcome(error: 'use_cod_collect');
    }
    if (shipment.paymentStatus != ShipmentPaymentStatus.paidToPlatform) {
      return const ShipmentActionOutcome(error: 'not_paid');
    }
    final DateTime now = DateTime.now();
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)
          ..[ShipmentStatus.delivered] = now;
    final Shipment delivered = shipment.copyWith(
      status: ShipmentStatus.delivered,
      paymentStatus: shipment.paymentStatus,
      deliveredAt: now,
      transitions: transitions,
      proofPhotoUrl: proofPhotoUrl ?? 'demo://proof/${shipment.id}.jpg',
    );
    _put(delivered);
    if (_currentId == shipmentId) _currentId = null;
    return const ShipmentActionOutcome(ok: true, paymentStatus: ShipmentPaymentStatus.paidToPlatform);
  }

  @override
  Future<ShipmentActionOutcome> collectCod(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || shipment.paymentStatus != ShipmentPaymentStatus.codToCarrier) {
      return const ShipmentActionOutcome(error: 'not_cod_or_not_yours');
    }
    final DateTime now = DateTime.now();
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)
          ..[ShipmentStatus.delivered] = now;
    final double fee =
        (shipment.collectOnDelivery * platformFeePercent / 100 * 100).round() / 100;
    walletBalance = ((walletBalance - fee) * 100).round() / 100;
    final Shipment delivered = shipment.copyWith(
      status: ShipmentStatus.delivered,
      paymentStatus: ShipmentPaymentStatus.codCollected,
      platformFee: fee,
      codCollectedAt: now,
      deliveredAt: now,
      transitions: transitions,
      proofPhotoUrl: 'demo://proof/${shipment.id}.jpg',
    );
    _put(delivered);
    if (_currentId == shipmentId) _currentId = null;
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: delivered.paymentStatus,
      codAmount: delivered.collectOnDelivery,
      platformFee: fee,
      walletBalance: walletBalance,
    );
  }

  /// Demo counterpart of `check_shipment_payment_deadlines()` (0054).
  ///
  /// A parcel whose captain never topped up loses its carrier and returns to the
  /// auction, so the next captain can take it. Returns the ids that were
  /// released, which is what the real RPC reports.
  List<String> expireUnpaid({DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    final List<String> released = <String>[];
    for (final Shipment shipment in _shipments.values.toList()) {
      final DateTime? deadline = shipment.paymentDeadline;
      if (shipment.carrierId.isEmpty || deadline == null) continue;
      if (shipment.paymentStatus != ShipmentPaymentStatus.pending) continue;
      if (!deadline.isBefore(at)) continue;
      _put(shipment.copyWith(
        status: ShipmentStatus.pending,
        carrierId: '',
        assignedAt: null,
        paymentDeadline: null,
      ));
      released.add(shipment.id);
    }
    return released;
  }

  /// Moves the shipment one step along its timeline.
  ///
  /// Both tiers walk the database's own four stages — `pending → assigned →
  /// picked_up → delivered` — because nothing sets `in_transit`, `at_hub` or
  /// `out_for_delivery`. Reaching `delivered` also fills the proof of delivery
  /// and clears the current shipment.
  void advance(String shipmentId) {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || !shipment.status.isLive) return;
    final List<ShipmentStatus> timeline = shipment.timeline;
    // `ShipmentTimeline.indexOf`, not `timeline.indexOf`: a row that still carries
    // a stage nothing sets (`in_transit`, `at_hub`, `out_for_delivery`) sits at
    // the pickup step, and a raw indexOf would answer -1 and freeze the parcel.
    final int index = ShipmentTimeline.indexOf(shipment.status, shipment.tier);
    if (index < 0 || index + 1 >= timeline.length) return;
    final ShipmentStatus next = timeline[index + 1];
    final DateTime now = DateTime.now();
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)..[next] = now;
    final Shipment updated = shipment.copyWith(
      status: next,
      transitions: transitions,
      carrier: shipment.carrier ?? demoCarrier,
      // The id travels with the carrier: a parcel that has one but no id looks
      // unassigned to every guard that asks `carrierId`, which is all of them.
      carrierId: shipment.carrierId.isEmpty ? demoCarrier.id : shipment.carrierId,
      deliveredAt: next == ShipmentStatus.delivered ? now : null,
      proofPhotoUrl: next == ShipmentStatus.delivered ? 'demo://proof/${shipment.id}.jpg' : null,
      proofSignatureUrl: next == ShipmentStatus.delivered && shipment.tier != RideTier.intra
          ? 'demo://signature/${shipment.id}.png'
          : null,
    );
    _put(updated);
    if (next == ShipmentStatus.delivered && _currentId == shipmentId) _currentId = null;
  }

  /// Test/demo helper: a shipment by id, ignoring the stream.
  Shipment? shipmentById(String id) => _shipments[id];

  /// Test/demo helper: every seeded shipment id, in insertion order.
  List<Shipment> get all => List<Shipment>.unmodifiable(_shipments.values);

  void dispose() {
    _controller.close();
  }

  void _put(Shipment shipment) {
    _shipments[shipment.id] = shipment;
    if (!_controller.isClosed) _controller.add(shipment);
  }
}
