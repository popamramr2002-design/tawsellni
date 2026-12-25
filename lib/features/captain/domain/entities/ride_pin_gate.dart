/// What the ride row itself says about its own PIN gate.
///
/// The gate has three inputs, and only the database owns all three:
/// `requests.ride_pin_verified_at` (written by `verify_ride_pin`, cleared by
/// `advance_trip('started')` because it is single use),
/// `requests.safety_snapshot -> require_ride_pin` (the rider's own switch), and
/// the ten-minute freshness window `advance_trip` applies.
///
/// A screen that trusts a boolean it set itself can start a trip nobody
/// verified; this type is what the start action reads instead.
class RidePinGate {
  const RidePinGate({required this.required, this.verifiedAt, this.requestId});

  /// `false` only when the rider turned `require_ride_pin` off for this ride.
  /// A missing snapshot counts as required, exactly like the SQL
  /// (`coalesce((snapshot->>'require_ride_pin')::boolean, true)`, 20261217).
  final bool required;

  /// `requests.ride_pin_verified_at`: when `verify_ride_pin` last accepted the
  /// rider's four digits. Null when nobody has entered them.
  final DateTime? verifiedAt;

  final String? requestId;

  /// `advance_trip` accepts a verification up to ten minutes old
  /// (`v_now - interval '10 minutes'`, 0057/20261217). The client reads the
  /// same window so it cannot be stricter than the server and deadlock a ride
  /// the database would have allowed.
  static const Duration freshness = Duration(minutes: 10);

  static const RidePinGate notRequired = RidePinGate(required: false);

  bool get verified {
    final DateTime? at = verifiedAt;
    return at != null && at.isAfter(DateTime.now().subtract(freshness));
  }

  /// Whether `advance_trip('started')` may run for this ride.
  bool get satisfied => !required || verified;
}
