import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/admin_catalogue.dart';
import '../data/admin_offline_store.dart';
import '../domain/entities/admin_models.dart';

class AdminRepository {
  final SupabaseClient client;
  final AdminCatalogue catalogue;
  final AdminOfflineStore store;
  AdminRepository(this.client) : catalogue = AdminCatalogue(client), store = AdminOfflineStore();

  Future<bool> isOnline() async {
    final r = await Connectivity().checkConnectivity();
    return r != ConnectivityResult.none;
  }

  Future<List<AdminServiceType>> serviceTypes({bool forceRefresh = false}) async {
    if (!forceRefresh && !(await isOnline())) {
      final c = await store.readCache<List<AdminServiceType>>('service_types', (d) => (d as List).map((e) => AdminServiceType.fromMap(Map<String, dynamic>.from(e as Map))).toList());
      if (c != null) return c;
    }
    final data = await catalogue.loadServiceTypes();
    await store.cache('service_types', data.map((e) => e.toMap()).toList());
    return data;
  }

  Future<List<AdminServiceCard>> serviceCards({bool forceRefresh = false}) async {
    if (!forceRefresh && !(await isOnline())) {
      final c = await store.readCache<List<AdminServiceCard>>('service_cards', (d) => (d as List).map((e) => AdminServiceCard.fromMap(Map<String, dynamic>.from(e as Map))).toList());
      if (c != null) return c;
    }
    final data = await catalogue.loadServiceCards();
    await store.cache('service_cards', data.map((e) => e.toMap()).toList());
    return data;
  }

  Future<List<AdminVehicle>> vehicles({bool forceRefresh = false}) async {
    if (!forceRefresh && !(await isOnline())) {
      final c = await store.readCache<List<AdminVehicle>>('vehicles', (d) => (d as List).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return AdminVehicle(key: m['key'].toString(), name: m['name'].toString(), serviceCodes: (m['service_codes'] as List?)?.map((x) => x.toString()).toList() ?? const [], seats: (m['seats'] as num?)?.toInt(), minWeight: (m['min_weight'] as num?)?.toDouble(), maxWeight: (m['max_weight'] as num?)?.toDouble(), description: (m['description'] ?? '').toString(), image: m['image']?.toString(), visible: m['visible'] != false, hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0);
      }).toList());
      if (c != null) return c;
    }
    final data = await catalogue.buildVehicles();
    await store.cache('vehicles', data.map((v) => {'key': v.key, 'name': v.name, 'service_codes': v.serviceCodes, 'seats': v.seats, 'min_weight': v.minWeight, 'max_weight': v.maxWeight, 'description': v.description, 'image': v.image, 'visible': v.visible, 'hourly_rate': v.hourlyRate}).toList());
    return data;
  }

  Future<Map<String, dynamic>> loadSetting(String key) async {
    if (!(await isOnline())) {
      final c = await store.readCache<Map<String, dynamic>>('setting_$key', (d) => Map<String, dynamic>.from(d as Map));
      if (c != null) return c;
    }
    final data = await catalogue.loadSetting(key);
    await store.cache('setting_$key', data);
    return data;
  }

  Future<void> writeSetting(String key, Map<String, dynamic> value) async {
    if (!(await isOnline())) { await store.enqueue({'op': 'write_setting', 'key': key, 'value': value}); return; }
    await catalogue.writeSetting(key, value);
    await store.cache('setting_$key', value);
  }

  Future<void> updateVehicleOption(String vehicleKey, {required bool visible, required double hourlyRate}) async {
    final current = await loadSetting('vehicle_options');
    final merged = Map<String, dynamic>.from(current);
    merged[vehicleKey] = {'visible': visible, 'hourly_rate': hourlyRate};
    await writeSetting('vehicle_options', merged);
  }

  Future<void> flushQueue() async {
    if (!(await isOnline())) return;
    final q = await store.dequeueAll();
    for (final m in q) {
      try {
        if (m['op'] == 'write_setting') await catalogue.writeSetting(m['key'].toString(), Map<String, dynamic>.from(m['value'] as Map));
      } catch (_) {}
    }
    await store.clearQueue();
  }

  RealtimeChannel subscribeTable(String table, void Function() onChange) {
    final channel = client.channel('admin_$table');
    channel.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: table, callback: (_) => onChange());
    channel.subscribe();
    return channel;
  }
}
