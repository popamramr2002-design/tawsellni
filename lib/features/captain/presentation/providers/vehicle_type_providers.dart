import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../vehicles/data/vehicle_type_cache.dart';
import '../../../vehicles/domain/entities/vehicle_type.dart';
import '../../../vehicles/presentation/providers/vehicle_type_providers.dart';
import 'captain_providers.dart';

/// One choice in the vehicle-type list.
typedef VehicleTypeOption = ({String id, String label});

/// The vehicle types a captain may register, from `vehicle_types`.
///
/// Only what the admin kept active is offered — plus the type of the vehicle he
/// already holds, even if the admin has since switched it off, so a captain is
/// never left unable to see or change the vehicle he is on.
final Provider<List<VehicleTypeOption>> vehicleTypesProvider =
    Provider<List<VehicleTypeOption>>((ref) {
  final List<VehicleType> catalogue =
      ref.watch(vehicleTypeCatalogueProvider).valueOrNull ?? const <VehicleType>[];
  final List<VehicleTypeOption> options = <VehicleTypeOption>[
    for (final VehicleType type in catalogue) (id: type.key, label: type.nameAr),
  ];
  final String? current = ref.watch(vehicleProvider).valueOrNull?.type;
  if (current != null &&
      current.isNotEmpty &&
      !options.any((VehicleTypeOption option) => option.id == current)) {
    options.add((id: current, label: VehicleTypeCache.labelOf(current)));
  }
  return List<VehicleTypeOption>.unmodifiable(options);
});
