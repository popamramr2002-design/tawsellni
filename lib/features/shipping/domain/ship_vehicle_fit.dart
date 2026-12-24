/// Whether a parcel that needs [shipmentVehicleKey] belongs on the board of a
/// captain or courier who works with [activeVehicleType].
///
/// Two vocabularies meet here:
///   * `shipments.vehicle_type` — the shipping catalogue (0033): bike,
///     motorcycle, tuk_tuk, car, quarter_ton, half_ton, truck, dyna, trailer.
///     The admin panel picks which of them a sender is offered, so a class can
///     be added without this file knowing it.
///   * `vehicles.type` — the vehicle a captain registered: scooter, tricycle,
///     fine, private, van, quarter_ton, half_ton, bus.
///
/// His words: «مش من الطبيعي إني طالب موتوسيكل يظهر لسيارة». The rule is
/// written as what a vehicle provably cannot carry, never as what it might:
///
///   * a two-wheel vehicle works the light classes only;
///   * a light class is offered to nothing but a two-wheel vehicle;
///   * a class this file does not recognise stays visible everywhere, because
///     hiding work a courier could have done is the worse mistake.
bool shipmentFitsVehicle({
  required String shipmentVehicleKey,
  required String? activeVehicleType,
}) {
  final String parcel = shipmentVehicleKey.trim().toLowerCase();
  final String vehicle = (activeVehicleType ?? '').trim().toLowerCase();
  // No vehicle chosen yet, or a parcel that named none: nothing to compare.
  if (parcel.isEmpty || vehicle.isEmpty) return true;
  // A class outside the catalogue (an admin-added key, a future one) is not a
  // mismatch this function can prove, so the card stays.
  if (!_knownShipmentClasses.contains(parcel)) return true;
  final bool light = _lightShipmentClasses.contains(parcel);
  return _twoWheelVehicleTypes.contains(vehicle) ? light : !light;
}

/// Scooter, tricycle, fine — the two-wheelers of `VehicleInfo.typeLabels`.
const Set<String> _twoWheelVehicleTypes = <String>{'scooter', 'tricycle', 'fine'};

/// The light parcel classes: what a two-wheeler works, and what a car is not
/// offered. They are the classes a sender books for a small parcel at
/// motorcycle rates.
const Set<String> _lightShipmentClasses = <String>{'bike', 'motorcycle', 'tuk_tuk'};

/// Every class the shipping catalogue (`ShipVehicleCatalog`) knows. Anything
/// else is left alone.
const Set<String> _knownShipmentClasses = <String>{
  'bike',
  'motorcycle',
  'tuk_tuk',
  'car',
  'quarter_ton',
  'half_ton',
  'truck',
  'dyna',
  'trailer',
};
