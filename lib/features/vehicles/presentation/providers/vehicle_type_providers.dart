import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/network/supabase_providers.dart';
import '../../../auth/presentation/providers/auth_controller.dart';
import '../../../rider_orders/presentation/providers/order_providers.dart';
import '../../data/vehicle_type_cache.dart';
import '../../data/vehicle_types_repository.dart';
import '../../domain/entities/vehicle_type.dart';

final Provider<VehicleTypesRepository> vehicleTypesRepositoryProvider =
    Provider<VehicleTypesRepository>((ref) {
  return VehicleTypesRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});

/// Every vehicle type the admin has active, in the admin's order.
///
/// `catalogRefreshTickProvider` is what the dashboard bumps after a save, so a
/// type added or renamed there reaches every list without a restart.
final FutureProvider<List<VehicleType>> vehicleTypeCatalogueProvider =
    FutureProvider<List<VehicleType>>((ref) async {
  ref.watch(catalogRefreshTickProvider);
  final List<VehicleType> types = await ref.watch(vehicleTypesRepositoryProvider).types();
  // The places that cannot await a provider read the same rows from the cache.
  VehicleTypeCache.apply(types);
  return types;
});

/// `vehicle_types.key` → the row, for the places that print a label.
final Provider<Map<String, VehicleType>> vehicleTypeIndexProvider =
    Provider<Map<String, VehicleType>>((ref) {
  final List<VehicleType> types =
      ref.watch(vehicleTypeCatalogueProvider).valueOrNull ?? const <VehicleType>[];
  return <String, VehicleType>{for (final VehicleType type in types) type.key: type};
});

/// The vehicles one service offers, each with its own fare. `serviceCode` is
/// `service_types.code` — «inside_city» for مندوب توصيل, «freight» for شحن.
final FutureProviderFamily<List<ServiceVehicleType>, String> serviceVehicleTypesProvider =
    FutureProvider.family<List<ServiceVehicleType>, String>((ref, String serviceCode) {
  ref.watch(catalogRefreshTickProvider);
  return ref.watch(vehicleTypesRepositoryProvider).serviceOffers(serviceCode);
});

/// `service_types.id` → the vehicle keys it offers, for the request feed.
final FutureProvider<Map<String, Set<String>>> serviceVehicleMapProvider =
    FutureProvider<Map<String, Set<String>>>((ref) {
  ref.watch(catalogRefreshTickProvider);
  return ref.watch(vehicleTypesRepositoryProvider).offersByServiceId();
});
