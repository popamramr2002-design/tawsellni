import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/admin_providers.dart';
import '../../domain/entities/admin_models.dart';

class AdminServicesScreen extends ConsumerWidget {
  const AdminServicesScreen({super.key});
  static const String screenKey = 'admin-services';
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminServiceTypesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('الخدمات')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (types) => ListView.builder(itemCount: types.length, itemBuilder: (_, i) {
          final t = types[i];
          return Card(child: ListTile(title: Text(t.name), subtitle: Text('${t.code} · ${t.variants.length} مركبة'), trailing: TextButton(onPressed: () => _showDetails(context, ref, t), child: const Text('تفاصيل'))));
        }),
      ),
      floatingActionButton: FloatingActionButton(onPressed: () => ref.invalidate(adminServiceTypesProvider), child: const Icon(Icons.refresh)),
    );
  }
  void _showDetails(BuildContext context, WidgetRef ref, AdminServiceType type) {
    final vehicles = ref.read(adminVehiclesProvider).valueOrNull ?? const [];
    final relevant = vehicles.where((v) => v.serviceCodes.contains(type.code)).toList();
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => _ServiceDetailsSheet(type: type, vehicles: relevant));
  }
}

class _ServiceDetailsSheet extends StatefulWidget {
  final AdminServiceType type; final List<AdminVehicle> vehicles;
  const _ServiceDetailsSheet({required this.type, required this.vehicles});
  @override State<_ServiceDetailsSheet> createState() => _ServiceDetailsSheetState();
}
class _ServiceDetailsSheetState extends State<_ServiceDetailsSheet> {
  late final Map<String, TextEditingController> _desc, _rate;
  late final Map<String, bool> _visible;
  @override void initState() {
    super.initState();
    _desc = {for (final v in widget.vehicles) v.key: TextEditingController(text: v.description)};
    _rate = {for (final v in widget.vehicles) v.key: TextEditingController(text: v.hourlyRate.toString())};
    _visible = {for (final v in widget.vehicles) v.key: v.visible};
  }
  @override void dispose() { for (final c in _desc.values) c.dispose(); for (final c in _rate.values) c.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    return DraggableScrollableSheet(expand: false, initialChildSize: 0.85, builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
      Text(widget.type.name, style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 8),
      Text('${widget.type.code} · ${widget.vehicles.length} مركبة'), const Divider(),
      for (final v in widget.vehicles) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(v.name, style: const TextStyle(fontWeight: FontWeight.bold))), Switch(value: _visible[v.key] ?? true, onChanged: (val) => setState(() => _visible[v.key] = val))]),
        TextField(controller: _desc[v.key], decoration: const InputDecoration(labelText: 'الوصف')),
        TextField(controller: _rate[v.key], decoration: const InputDecoration(labelText: 'السعر بالساعة'), keyboardType: TextInputType.number),
      ]))),
      const SizedBox(height: 12),
      FilledButton(onPressed: () async {
        final container = ProviderScope.containerOf(context);
        final repo = container.read(adminRepositoryProvider);
        if (repo == null) return;
        for (final v in widget.vehicles) {
          await repo.updateVehicleOption(v.key, visible: _visible[v.key] ?? true, hourlyRate: double.tryParse(_rate[v.key]!.text) ?? v.hourlyRate);
        }
        if (context.mounted) Navigator.pop(context);
      }, child: const Text('حفظ')),
    ]));
  }
}
