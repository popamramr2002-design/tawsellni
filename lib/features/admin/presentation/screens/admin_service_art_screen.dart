import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/admin_providers.dart';

class AdminServiceArtScreen extends ConsumerWidget {
  const AdminServiceArtScreen({super.key});
  static const String screenKey = 'admin-service-art';
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminServiceCardsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('صور الخدمات')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (cards) => ListView.builder(itemCount: cards.length, itemBuilder: (_, i) {
          final c = cards[i];
          return Card(child: ListTile(
            leading: c.image != null ? Image.network(c.image!, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)) : const Icon(Icons.image_not_supported),
            title: Text(c.nameAr), subtitle: Text(c.code),
          ));
        }),
      ),
    );
  }
}
