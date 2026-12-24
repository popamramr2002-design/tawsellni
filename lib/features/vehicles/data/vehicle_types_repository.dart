import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/vehicle_type.dart';

/// Reads the one vehicle catalogue: `vehicle_types`, and the list each service
/// offers from `service_vehicle_types`.
///
/// Nothing is cached here and nothing is defaulted: an empty answer means the
/// admin has not created the row, and the screens say so rather than inventing
/// a vehicle the database does not have.
class VehicleTypesRepository {
  VehicleTypesRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  static const String _typeColumns =
      'key, name_ar, name_en, icon, description_ar, max_weight_kg, active, sort_order, legacy_key';

  bool get _offline => _demo || _client == null || _userId == null;

  /// Every vehicle type, active ones only unless asked otherwise.
  Future<List<VehicleType>> types({bool includeInactive = false}) async {
    if (_offline) return const <VehicleType>[];
    try {
      final List<dynamic> rows = includeInactive
          ? await _client!
              .from('vehicle_types')
              .select(_typeColumns)
              .order('sort_order')
              .order('name_ar')
          : await _client!
              .from('vehicle_types')
              .select(_typeColumns)
              .eq('active', true)
              .order('sort_order')
              .order('name_ar');
      return rows
          .map((dynamic row) => VehicleType.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error) {
      throw AppException(
        kArabicStrings['errorVehicleTypesLoad']!,
        code: 'vehicle_types_load_failed',
        cause: error,
      );
    }
  }

  /// The vehicles a service offers, each with its own fare, in the admin's
  /// order. `serviceCode` is `service_types.code` («inside_city», «freight» …).
  Future<List<ServiceVehicleType>> serviceOffers(String serviceCode) async {
    if (_offline || serviceCode.trim().isEmpty) return const <ServiceVehicleType>[];
    try {
      final dynamic service = await _client!
          .from('service_types')
          .select('id')
          .eq('code', serviceCode.trim())
          .maybeSingle();
      if (service is! Map) return const <ServiceVehicleType>[];
      final String serviceId = Json.str(service['id']);

      final List<dynamic> links = await _client!
          .from('service_vehicle_types')
          .select('vehicle_type_key, base_fare, per_km, min_fare, sort_order, active')
          .eq('service_type_id', serviceId)
          .eq('active', true)
          .order('sort_order');

      final Map<String, VehicleType> byKey = <String, VehicleType>{
        for (final VehicleType type in await types()) type.key: type,
      };

      final List<ServiceVehicleType> offers = <ServiceVehicleType>[];
      for (final dynamic raw in links) {
        final Map<String, dynamic> link = Json.map(raw);
        final VehicleType? type = byKey[Json.str(link['vehicle_type_key'])];
        // A link whose type is missing or switched off is not offered: the
        // admin deactivating a type must remove it from every service at once.
        if (type == null) continue;
        offers.add(
          ServiceVehicleType(
            serviceTypeId: serviceId,
            vehicleType: type,
            baseFare: link['base_fare'] == null ? null : Json.dbl(link['base_fare']),
            perKm: link['per_km'] == null ? null : Json.dbl(link['per_km']),
            minFare: link['min_fare'] == null ? null : Json.dbl(link['min_fare']),
            sortOrder: Json.integer(link['sort_order']),
            active: Json.boolean(link['active'], true),
          ),
        );
      }
      return List<ServiceVehicleType>.unmodifiable(offers);
    } catch (error) {
      throw AppException(
        kArabicStrings['errorServiceVehicleTypesLoad']!,
        code: 'service_vehicle_types_load_failed',
        cause: error,
      );
    }
  }

  /// `service_types.id` → the vehicle keys that service offers.
  ///
  /// The request feed needs this map to answer one question per card without a
  /// round trip: which vehicles does this request belong to. Keyed by id
  /// because that is what `requests.service_type_id` holds.
  Future<Map<String, Set<String>>> offersByServiceId() async {
    if (_offline) return const <String, Set<String>>{};
    try {
      final List<dynamic> links = await _client!
          .from('service_vehicle_types')
          .select('service_type_id, vehicle_type_key, active')
          .eq('active', true);
      final Map<String, Set<String>> out = <String, Set<String>>{};
      for (final dynamic raw in links) {
        final Map<String, dynamic> link = Json.map(raw);
        final String id = Json.str(link['service_type_id']);
        final String key = Json.str(link['vehicle_type_key']);
        if (id.isEmpty || key.isEmpty) continue;
        out.putIfAbsent(id, () => <String>{}).add(key);
      }
      return out;
    } catch (error) {
      throw AppException(
        kArabicStrings['errorServicesVehicleTypesLoad']!,
        code: 'services_vehicle_types_load_failed',
        cause: error,
      );
    }
  }
}
