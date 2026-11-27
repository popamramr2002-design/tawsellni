import '../../features/rides/data/ride_repository.dart';

/// Client-side idempotency for ride creation (F8.1).
///
/// The app inserts `requests` directly, so there is no RPC to wrap: the key is
/// written into `requests.idempotency_key`, and `requests_rider_idempotency_key`
/// (0045) makes the pair `(rider_id, idempotency_key)` unique. A double tap, a
/// timeout-retry or a rebuild that re-sends the insert therefore creates one
/// ride, and a duplicate-key error is answered by reading the existing row.
///
/// The key derives from the booking content plus a time bucket, so two taps on
/// the same form in the same window collide on purpose, while the same route
/// booked an hour later does not.
class IdempotencyKey {
  IdempotencyKey._();

  static const Duration defaultWindow = Duration(minutes: 2);

  static String forBooking({
    required RideBookingDraft draft,
    required String riderId,
    required DateTime at,
    Duration window = defaultWindow,
  }) {
    final int bucket = at.toUtc().millisecondsSinceEpoch ~/ window.inMilliseconds;
    final String material = <Object>[
      riderId,
      draft.from.lat.toStringAsFixed(5),
      draft.from.lng.toStringAsFixed(5),
      draft.to.lat.toStringAsFixed(5),
      draft.to.lng.toStringAsFixed(5),
      draft.quote.total.toStringAsFixed(2),
      draft.paymentMethod,
      bucket,
    ].join('|');
    return 'ride_${_fnv1a64(material)}';
  }

  /// FNV-1a 64-bit, hex. A hash only needs to be stable and collision-resistant
  /// for one rider's two-minute window; no crypto dependency is warranted.
  static String _fnv1a64(String input) {
    const int prime = 0x100000001b3;
    int hash = 0xcbf29ce484222325;
    for (final int byte in input.codeUnits) {
      hash ^= byte;
      hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
