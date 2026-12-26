/// How many addresses one account may keep, as the operator sets it in the panel.
///
/// His rule: «حد العناوين من البانل مش رقم في الكود». The number used to live in
/// `DeliveryAddress.maxAddresses` as a constant, so moving it was a code change
/// and a release. It is read from `app_settings.booking_rules.max_saved_addresses`
/// by `BookingRules.applyRemote()`, which already runs at startup and on every
/// home refresh, and it lands here so the entity, the store and the two sheets
/// all read one value without any of them importing the network layer.
///
/// The shipped default is 3, which is what the app had before the row existed,
/// so a device that has never reached the panel behaves exactly as it did.
class AddressRules {
  const AddressRules._();

  /// What the app ships with before it has read the panel.
  static const int shippedDefault = 3;

  /// The panel's floor and ceiling. Below 1 a rider cannot keep even a home
  /// address; above 20 the list stops being a list a thumb can reach.
  static const int min = 1;
  static const int max = 20;

  static int _maxSaved = shippedDefault;

  /// How many addresses one account may keep.
  static int get maxSaved => _maxSaved;

  /// Applies the panel's value. Anything unusable keeps the number we have, so a
  /// bad row cannot lock a rider out of their own address book.
  static void apply(Object? raw) {
    final int? parsed = raw is num ? raw.toInt() : int.tryParse('$raw'.trim());
    if (parsed == null) return;
    _maxSaved = parsed.clamp(min, max);
  }

  /// Back to the shipped number. For tests, so one test cannot leak a limit into
  /// the next.
  static void reset() => _maxSaved = shippedDefault;
}
