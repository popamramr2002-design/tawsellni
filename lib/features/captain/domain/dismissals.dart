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
/// Why a row is in a dismissal table, because the two answers are not the same
/// promise.
///
/// `putAway` is the captain's: the work leaves his board and stays away until it
/// changes. `refused` is the courier's, and his rule is the opposite — «وعند عمل
/// تحديث لقائمة الطلبات يظهر الطلب مرة أخرى» — so the row is a record of the
/// refusal for the owner to see, and it never hides the parcel from him.
enum DismissalSource {
  putAway,
  refused;

  static DismissalSource fromDb(Object? raw) =>
      raw == 'refused' ? DismissalSource.refused : DismissalSource.putAway;

  String get db => this == DismissalSource.refused ? 'refused' : 'put_away';
}

bool stillDismissed({required DateTime? dismissedAt, required DateTime? changedAt}) {
  if (dismissedAt == null) return false;
  if (changedAt == null) return true;
  return !changedAt.isAfter(dismissedAt);
}
