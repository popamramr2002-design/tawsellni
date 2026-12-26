import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/entities/admin_models.dart';

const kRideServiceCode = 'ride';

/// The `ride:<key>` keys the rider booking screen actually reads
/// (`RideVehicleCatalog` in `lib/features/rides/domain/ride_vehicles.dart`).
///
/// They used to be `car` and `tuktuk`, which the app never looked up: hiding a
/// vehicle from this screen wrote `ride:car` and left `ride:private` untouched,
/// so the card stayed on the rider's screen.
const kRideVehicleKeys = ['scooter', 'private', 'tricycle', 'van', 'bus'];
/// Fallback only: the name of a class belongs to `vehicle_types.name_ar`, the row
/// the panel edits. This list had drifted from it (`tricycle` is «تروسيكل» in the
/// row), and the admin screen showed a name the panel never wrote.
const kRideVehicleLabels = ['موتوسيكل', 'ملاكي', 'تروسيكل', 'فان', 'أتوبيس'];

class AdminCatalogue {
  final SupabaseClient client;
  AdminCatalogue(this.client);

  Future<List<AdminServiceType>> loadServiceTypes() async {
    final res = await client.from('service_types').select('id, code, name, sort_order, active').order('sort_order', ascending: true);
    return (res as List).map((e) => AdminServiceType.fromMap(e as Map<String, dynamic>)).toList();
  }

  Future<List<AdminServiceCard>> loadServiceCards() async {
    try {
      final res = await client.from('services').select('code, name_ar, name_en, description, category, pricing_model, active, requires_tracking, requires_approval, sort_order, image_url').order('sort_order', ascending: true);
      return (res as List).map((e) => AdminServiceCard.fromMap(e as Map<String, dynamic>)).toList();
    } catch (_) { return const []; }
  }

  /// The Arabic name of every vehicle class, from the row the panel edits.
  /// The classes each scope offers, as `service_type_id` -> vehicle keys.
  ///
  /// This is `service_vehicle_types`, the rows a captain is matched against.
  /// `service_types.variants` was a second list the matching never read.
  Future<Map<String, List<String>>> loadScopeClasses() async {
    try {
      final res = await client
          .from('service_vehicle_types')
          .select('service_type_id, vehicle_type_key, active, sort_order')
          .order('sort_order');
      final out = <String, List<String>>{};
      for (final dynamic row in res as List) {
        final Map<String, dynamic> map = Map<String, dynamic>.from(row as Map);
        if (map['active'] == false) continue;
        final String? id = map['service_type_id']?.toString();
        final String? key = map['vehicle_type_key']?.toString();
        if (id == null || key == null) continue;
        (out[id] ??= <String>[]).add(key);
      }
      return out;
    } catch (_) {
      return const <String, List<String>>{};
    }
  }

  Future<Map<String, String>> loadVehicleTypeNames() async {
    try {
      final res = await client.from('vehicle_types').select('key, name_ar');
      final out = <String, String>{};
      for (final dynamic row in res as List) {
        final Map<String, dynamic> map = Map<String, dynamic>.from(row as Map);
        final String? key = map['key']?.toString();
        final String? name = map['name_ar']?.toString();
        if (key != null && name != null && name.trim().isNotEmpty) out[key] = name;
      }
      return out;
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<Map<String, dynamic>> loadSetting(String key) async {
    try {
      final res = await client.from('app_settings').select('value').eq('key', key).maybeSingle();
      final v = res?['value'];
      if (v is Map<String, dynamic>) return v;
      if (v is Map) return Map<String, dynamic>.from(v);
      return <String, dynamic>{};
    } catch (_) { return <String, dynamic>{}; }
  }

  Future<Map<String, AdminVehicleDetail>> loadVehicleDetails() async {
    final m = await loadSetting('vehicle_details');
    return m.map((k, v) => MapEntry(k, AdminVehicleDetail.fromMap(v is Map ? Map<String, dynamic>.from(v) : {})));
  }

  Future<Map<String, String>> loadServiceArt() async {
    final m = await loadSetting('service_art');
    final out = <String, String>{};
    m.forEach((k, v) { if (v is Map && v['image'] != null) out[k] = v['image'].toString(); });
    return out;
  }

  Future<Map<String, AdminVehicleOption>> loadVehicleOptions() async {
    final m = await loadSetting('vehicle_options');
    return m.map((k, v) => MapEntry(k, AdminVehicleOption.fromMap(v is Map ? Map<String, dynamic>.from(v) : {})));
  }

  Future<List<AdminVehicle>> buildVehicles() async {
    final types = await loadServiceTypes();
    // The class names come from `vehicle_types`, so the panel decides them.
    final classNames = await loadVehicleTypeNames();
    final classesByScope = await loadScopeClasses();
    final details = await loadVehicleDetails();
    final art = await loadServiceArt();
    final options = await loadVehicleOptions();
    final hasRide = types.any((t) => t.code == kRideServiceCode);
    final byKey = <String, AdminVehicle>{};

    for (final service in types) {
      for (final classKey in classesByScope[service.id] ?? const <String>[]) {
        final variant = classNames[classKey] ?? classKey;
        final key = '${service.code}:$variant';
        final detail = details[key] ?? const AdminVehicleDetail();
        final image = art[key];
        final opt = options[key] ?? const AdminVehicleOption();
        final cur = byKey[key];
        if (cur == null) {
          byKey[key] = AdminVehicle(key: key, name: variant, serviceCodes: [service.code], seats: detail.seats, minWeight: detail.minWeightKg, maxWeight: detail.maxWeightKg, description: detail.description ?? '', image: image, visible: opt.visible, hourlyRate: opt.hourlyRate);
        } else {
          byKey[key] = cur.copyWith(serviceCodes: [...cur.serviceCodes, service.code], image: cur.image ?? image, seats: cur.seats ?? detail.seats);
        }
      }
    }
    if (hasRide) {
      for (var i = 0; i < kRideVehicleKeys.length; i++) {
        final key = 'ride:${kRideVehicleKeys[i]}';
        final detail = details[key] ?? const AdminVehicleDetail();
        final image = art[key];
        final opt = options[key] ?? const AdminVehicleOption();
        byKey[key] = AdminVehicle(key: key, name: classNames[kRideVehicleKeys[i]] ?? kRideVehicleLabels[i], serviceCodes: const [kRideServiceCode], seats: detail.seats, minWeight: detail.minWeightKg, maxWeight: detail.maxWeightKg, description: detail.description ?? '', image: image, visible: opt.visible, hourlyRate: opt.hourlyRate);
      }
    }
    final list = byKey.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  Future<void> writeSetting(String key, Map<String, dynamic> value) async {
    await client.from('app_settings').upsert({'key': key, 'value': value, 'updated_at': DateTime.now().toIso8601String()});
  }
}
