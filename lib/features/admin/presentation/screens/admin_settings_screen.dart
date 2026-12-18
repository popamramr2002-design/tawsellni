import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/admin_repository.dart';
import '../providers/admin_providers.dart';

class AdminSettingsScreen extends ConsumerStatefulWidget {
  const AdminSettingsScreen({super.key});
  static const String screenKey = 'admin-settings';
  @override
  ConsumerState<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}
class _AdminSettingsScreenState extends ConsumerState<AdminSettingsScreen> {
  final List<String> _keys = const ['vehicle_details', 'service_art', 'vehicle_options'];
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(children: _keys.map((k) => ListTile(title: Text(k), trailing: const Icon(Icons.chevron_right), onTap: () async {
        final repo = ref.read(adminRepositoryProvider);
        if (repo == null) return;
        final v = await repo.loadSetting(k);
        if (!context.mounted) return;
        showDialog(context: context, builder: (_) => AlertDialog(title: Text(k), content: SingleChildScrollView(child: Text(v.toString())), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))]));
      })).toList()),
    );
  }
}
