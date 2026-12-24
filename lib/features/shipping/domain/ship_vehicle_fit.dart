/// Whether a parcel booked for [shipmentVehicleKey] belongs on the board of a
/// captain or courier who works with [activeVehicleType].
///
/// Both sides are the same key: `shipments.vehicle_type` holds the catalogue
/// key the sender picked, and `vehicles.type` holds the key of the vehicle the
/// captain activated. His rule is exact — «مش عايز سائق مركبة يشوف طلب مركبة
/// أخرى» — so this compares the two keys and nothing else. No list of vehicle
/// types lives here: the admin owns the catalogue, and a class added there
/// matches by its own key without a code change.
///
/// Two cases are not mismatches:
///   * a parcel that named no vehicle (a row written before the picker was
///     required) stays visible to everyone — it is not another vehicle's work;
///   * a captain with no active vehicle is not filtered at all.
bool shipmentFitsVehicle({
  required String shipmentVehicleKey,
  required String? activeVehicleType,
}) {
  final String parcel = shipmentVehicleKey.trim().toLowerCase();
  final String vehicle = (activeVehicleType ?? '').trim().toLowerCase();
  if (parcel.isEmpty || vehicle.isEmpty) return true;
  return parcel == vehicle;
}
