/// What the money of one finished trip left in the captain's ledger.
///
/// `trips.final_price` and `trips.commission_amount` say what the trip was
/// worth. They do not say what was recorded as moving, and the two are not the
/// same question:
///
///  * `complete_trip` writes a `commission` debit and a `trip_earning` row.
///  * `rider_confirm_delivery` — the customer confirming instead of the captain
///    completing — writes neither, and leaves `commission_amount` at its default
///    zero. A screen that read only the trip row would print a full fare as
///    "what reached you" for a trip nothing was ever recorded against.
///
/// So the ledger is read, and when it cannot be read the screen says that
/// rather than filling the line with a number it made up.
class TripLedger {
  const TripLedger({
    this.commission,
    this.net,
    this.netMovedBalance = false,
    this.read = true,
  });

  /// The commission charged, as a positive amount: the magnitude of the
  /// `commission` row. Null when the ledger holds no such row.
  final double? commission;

  /// The `trip_earning` amount — the captain's share of this trip.
  final double? net;

  /// Whether that earning moved the wallet balance (`affects_balance`).
  ///
  /// False for a cash trip: the rider paid him in hand, so the row describes
  /// money the platform never held. True for a wallet trip, where the fare was
  /// credited and the commission debited.
  final bool netMovedBalance;

  /// False when the read itself failed. The screen then shows what the trip row
  /// knows and says the rest could not be read.
  final bool read;

  /// No row at all: nothing was recorded against this trip.
  bool get isEmpty => read && commission == null && net == null;

  /// The ledger was read and holds at least one of the two rows.
  bool get hasRows => read && !isEmpty;

  static const TripLedger none = TripLedger();
  static const TripLedger unread = TripLedger(read: false);
}
