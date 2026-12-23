import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/captain_models.dart';

/// One choice in the vehicle-type list.
typedef VehicleTypeOption = ({String id, String label});

/// The vehicle types a captain may choose.
///
/// The list is a constant today, and it sits behind a provider so the source can
/// become the admin panel's without touching a screen: replace the body with a
/// repository read and every dropdown that watches this follows.
final Provider<List<VehicleTypeOption>> vehicleTypesProvider =
    Provider<List<VehicleTypeOption>>(
  (Ref ref) => VehicleInfo.typeLabels.entries
      .map((MapEntry<String, String> e) => (id: e.key, label: e.value))
      .toList(growable: false),
);
