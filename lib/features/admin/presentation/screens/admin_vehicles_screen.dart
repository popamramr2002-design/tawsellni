import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/admin_providers.dart';

class AdminVehiclesScreen extends ConsumerWidget {
  const AdminVehiclesScreen({super.key});
  static const String screenKey = 'admin-vehicles';
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminVehiclesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('المركبات')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (vehicles) => ListView.builder(itemCount: vehicles.length, itemBuilder: (_, i) {
          final v = vehicles[i];
          return Card(child: ListTile(
            title: Text(v.name),
            subtitle: Text('${v.serviceCodes.join(", ")} · ${v.visible ? "ظاهرة" : "مخفية"}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(value: v.visible, onChanged: (val) async {
                final repo = ref.read(adminRepositoryProvider);
                if (repo == null) return;
                await repo.updateVehicleOption(v.key, visible: val, hourlyRate: v.hourlyRate);
                ref.invalidate(adminVehiclesProvider);
              }),
              IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                final repo = ref.read(adminRepositoryProvider);
                if (repo == null) return;
                if (v.key.startsWith('ride:')) await repo.updateVehicleOption(v.key, visible: false, hourlyRate: v.hourlyRate);
                ref.invalidate(adminVehiclesProvider);
              }),
            ]),
          ));
        }),
      ),
      floatingActionButton: FloatingActionButton(onPressed: () => ref.invalidate(adminVehiclesProvider), child: const Icon(Icons.refresh)),
    );
  }
}
