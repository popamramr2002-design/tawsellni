import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';

class SavedAddress {
  const SavedAddress({required this.label, required this.address});

  final String label;
  final String address;

  Map<String, dynamic> toJson() => <String, dynamic>{'label': label, 'address': address};

  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
        label: json['label']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
      );
}

/// Offline-first saved addresses (device storage) used to prefill pickup/drop-off.
class SavedAddressesController extends StateNotifier<List<SavedAddress>> {
  SavedAddressesController() : super(const <SavedAddress>[]) {
    _load();
  }

  static const String _key = 'saved_addresses';

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null) return;
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      state = decoded
          .map((dynamic item) => SavedAddress.fromJson(Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
    } catch (_) {
      state = const <SavedAddress>[];
    }
  }

  Future<void> add(SavedAddress address) async {
    state = <SavedAddress>[...state, address];
    await _persist();
  }

  Future<void> remove(int index) async {
    final List<SavedAddress> next = List<SavedAddress>.of(state)..removeAt(index);
    state = next;
    await _persist();
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state.map((SavedAddress a) => a.toJson()).toList()));
  }
}

final StateNotifierProvider<SavedAddressesController, List<SavedAddress>> savedAddressesProvider =
    StateNotifierProvider<SavedAddressesController, List<SavedAddress>>(
  (ref) => SavedAddressesController(),
);

class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final TextEditingController label = TextEditingController();
    final TextEditingController address = TextEditingController();
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('عنوان جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: label,
              decoration: const InputDecoration(labelText: 'اسم العنوان (بيت، عمل...)'),
            ),
            AppSpacing.h12,
            TextField(
              controller: address,
              decoration: const InputDecoration(labelText: 'العنوان بالتفصيل'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (saved == true && label.text.trim().isNotEmpty && address.text.trim().isNotEmpty) {
      await ref
          .read(savedAddressesProvider.notifier)
          .add(SavedAddress(label: label.text.trim(), address: address.text.trim()));
      if (context.mounted) showAppSnack(context, 'تم حفظ العنوان');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SavedAddress> addresses = ref.watch(savedAddressesProvider);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('العناوين المحفوظة')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('إضافة'),
      ),
      body: addresses.isEmpty
          ? StateViews.empty(
              title: 'لا توجد عناوين محفوظة',
              message: 'احفظ بيتك ومكان عملك لتسريع طلبك في المرات القادمة.',
              icon: Icons.bookmark_border_rounded,
              actionLabel: 'إضافة عنوان',
              onAction: () => _add(context, ref),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 96),
              itemCount: addresses.length,
              separatorBuilder: (_, __) => AppSpacing.h8,
              itemBuilder: (BuildContext context, int index) => AppCard(
                child: Row(
                  children: <Widget>[
                    Icon(Icons.location_on_rounded, color: AppColors.primary),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(addresses[index].label, style: theme.textTheme.titleSmall),
                          Text(addresses[index].address, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          ref.read(savedAddressesProvider.notifier).remove(index),
                      icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
