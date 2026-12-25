/// The one rule both dismissal tables obey.
///
/// A captain can put work away — a request from the board, a parcel from the
/// auction — and it stays away until the work itself changes. Each dismissal
/// records the version of the row the captain said no to, so a request the
/// customer re-prices, or a parcel the sender re-addresses, comes back to him as
/// a new offer.
///
/// The state lives in two tables (`captain_request_dismissals`,
/// `shipment_dismissals`) because a parcel is a `shipments` row and the request
/// table's key refuses it. The *rule* lives here, once, so the two cannot drift
/// into "one comes back, the other does not" without a test going red.
bool stillDismissed({required DateTime? dismissedAt, required DateTime? changedAt}) {
  if (dismissedAt == null) return false;
  if (changedAt == null) return true;
  return !changedAt.isAfter(dismissedAt);
}
