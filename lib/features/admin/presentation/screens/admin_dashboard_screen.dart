import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/admin_providers.dart';
import '../../data/admin_repository.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});
  static const String screenKey = 'admin-dashboard';
  @override
  ConsumerState<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  final List<RealtimeChannel> _channels = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _setup());
  }
  void _setup() {
    final repo = ref.read(adminRepositoryProvider);
    if (repo == null) return;
    for (final t in ['service_types', 'services', 'app_settings']) {
      _channels.add(repo.subscribeTable(t, () {
        ref.invalidate(adminServiceTypesProvider);
        ref.invalidate(adminServiceCardsProvider);
        ref.invalidate(adminVehiclesProvider);
      }));
    }
    repo.flushQueue();
  }
  @override
  void dispose() {
    for (final c in _channels) c.unsubscribe();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final types = ref.watch(adminServiceTypesProvider);
    final vehicles = ref.watch(adminVehiclesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('لوحة التحكم')),
      body: ListView(padding: const EdgeInsets.all(AppSpacing.s16), children: [
        _tile(context, 'الخدمات', Icons.miscellaneous_services, '/admin/services', types.when(data: (d) => '${d.length} خدمة', loading: () => '...', error: (_, __) => 'خطأ')),
        _tile(context, 'المركبات', Icons.directions_car, '/admin/vehicles', vehicles.when(data: (d) => '${d.length} مركبة', loading: () => '...', error: (_, __) => 'خطأ')),
        _tile(context, 'صور الخدمات', Icons.image, '/admin/service-art', 'إدارة الصور'),
        _tile(context, 'الإعدادات', Icons.settings, '/admin/settings', 'إعدادات التطبيق'),
      ]),
    );
  }
  Widget _tile(BuildContext context, String title, IconData icon, String route, String subtitle) => Card(child: ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(subtitle), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(route)));
}
