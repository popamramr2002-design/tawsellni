import 'dart:async';

import '../../../core/logic/tier_detector.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../domain/entities/shipment_models.dart';
import 'shipment_repository.dart';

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
  final StreamController<Shipment> _controller = StreamController<Shipment>.broadcast();

  String? _currentId;
  int _sequence = 0;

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
    vehicleModel: 'إيسوزو دينا',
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
      vehicleKey: 'dyna',
      vehicleLabel: 'دينا',
      paymentMethod: 'wallet',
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
      vehicleKey: draft.vehicleKey,
      vehicleLabel: draft.vehicleLabel,
      paymentMethod: draft.paymentMethod,
      price: draft.quote.total,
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
            if (shipment.status == ShipmentStatus.pending && shipment.carrierId.isEmpty) shipment,
        ];

    yield open();
    yield* _controller.stream.map((Shipment _) => open());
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
    final Shipment assigned = shipment.copyWith(
      carrierId: demoCarrier.id,
      carrier: demoCarrier,
      assignedAt: DateTime.now(),
      paymentStatus:
          cod ? ShipmentPaymentStatus.codToCarrier : ShipmentPaymentStatus.paidToPlatform,
      codAmount: cod ? shipment.collectOnDelivery : null,
    );
    _put(assigned);
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: assigned.paymentStatus,
      walletBalance: 500,
      amountDue: 0,
      codAmount: cod ? assigned.collectOnDelivery : null,
    );
  }

  @override
  Future<ShipmentActionOutcome> payShipment(String shipmentId) async {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null ||
        shipment.carrierId.isEmpty ||
        shipment.paymentStatus != ShipmentPaymentStatus.pending) {
      return const ShipmentActionOutcome(error: 'not_found_or_paid');
    }
    final Shipment paid = shipment.copyWith(
      paymentStatus: ShipmentPaymentStatus.paidToPlatform,
      paymentChannel: ShipmentPaymentChannel.wallet,
    );
    _put(paid);
    return ShipmentActionOutcome(
      ok: true,
      paymentStatus: paid.paymentStatus,
      walletBalance: 500 - paid.price,
    );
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
    final double fee = (shipment.collectOnDelivery * 0.15 * 100).round() / 100;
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
      walletBalance: 500 - fee,
    );
  }

  /// Moves the shipment one step along its tier timeline.
  ///
  /// An `intra` parcel walks `pending → in_transit → delivered`; freight walks
  /// all six steps. Reaching `delivered` also fills the proof of delivery and
  /// clears the current shipment.
  void advance(String shipmentId) {
    final Shipment? shipment = _shipments[shipmentId];
    if (shipment == null || !shipment.status.isLive) return;
    final List<ShipmentStatus> timeline = shipment.timeline;
    final int index = timeline.indexOf(shipment.status);
    if (index < 0 || index + 1 >= timeline.length) return;
    final ShipmentStatus next = timeline[index + 1];
    final DateTime now = DateTime.now();
    final Map<ShipmentStatus, DateTime> transitions =
        Map<ShipmentStatus, DateTime>.from(shipment.transitions)..[next] = now;
    final Shipment updated = shipment.copyWith(
      status: next,
      transitions: transitions,
      carrier: shipment.carrier ?? demoCarrier,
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
