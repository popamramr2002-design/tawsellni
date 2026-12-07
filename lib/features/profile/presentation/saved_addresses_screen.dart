import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rides/presentation/widgets/location_picker_sheet.dart';

enum AddressType { home, work, other }

class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.label,
    required this.address,
    required this.lat,
    required this.lng,
    required this.type,
  });

  final String id;
  final String label;
  final String address;
  final double lat;
  final double lng;
  final AddressType type;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label,
        'address': address,
        'lat': lat,
        'lng': lng,
        'type': type.name,
      };

  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
        id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
        label: json['label']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
        lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
        lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
        type: AddressType.values.firstWhere(
          (AddressType e) => e.name == json['type'],
          orElse: () => AddressType.other,
        ),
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
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'اختر العنوان من الخريطة',
    );
    if (place == null || !context.mounted) return;

    final AddressType? type = await showModalBottomSheet<AddressType>(
      context: context,
      builder: (BuildContext ctx) => const _AddressTypeSheet(),
    );
    if (type == null || !context.mounted) return;

    final String label = switch (type) {
      AddressType.home => 'البيت',
      AddressType.work => 'العمل',
      AddressType.other => 'أخرى',
    };

    final SavedAddress saved = SavedAddress(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      label: label,
      address: place.label,
      lat: place.lat,
      lng: place.lng,
      type: type,
    );

    await ref.read(savedAddressesProvider.notifier).add(saved);
    if (context.mounted) showAppSnack(context, 'تم حفظ العنوان');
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
              itemBuilder: (BuildContext context, int index) {
                final SavedAddress addr = addresses[index];
                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            addr.type == AddressType.home
                                ? Icons.home_rounded
                                : addr.type == AddressType.work
                                    ? Icons.work_rounded
                                    : Icons.location_on_rounded,
                            color: AppColors.primary,
                          ),
                          AppSpacing.w12,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(addr.label, style: theme.textTheme.titleSmall),
                                Text(addr.address, style: theme.textTheme.bodySmall),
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
                      AppSpacing.h8,
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          height: 80,
                          child: FlutterMap(
                            options: MapOptions(
                              initialCenter: LatLng(addr.lat, addr.lng),
                              initialZoom: 15,
                              interactionOptions: InteractionOptions(flags: InteractiveFlag.none),
                            ),
                            children: <Widget>[
                              TileLayer(
                                urlTemplate:
                                    'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png',
                                subdomains: const <String>['a', 'b', 'c', 'd'],
                                userAgentPackageName: 'com.tawsila.app',
                              ),
                              MarkerLayer(
                                markers: <Marker>[
                                  Marker(
                                    point: LatLng(addr.lat, addr.lng),
                                    child: Icon(Icons.location_on, color: AppColors.danger, size: 24),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _AddressTypeSheet extends StatelessWidget {
  const _AddressTypeSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: AppSpacing.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('اختر نوع العنوان', style: Theme.of(context).textTheme.titleLarge),
            AppSpacing.h12,
            _TypeTile(
              key: const ValueKey<String>('address-type-home'),
              icon: Icons.home_rounded,
              label: 'البيت',
              onTap: () => Navigator.of(context).pop(AddressType.home),
            ),
            _TypeTile(
              key: const ValueKey<String>('address-type-work'),
              icon: Icons.work_rounded,
              label: 'العمل',
              onTap: () => Navigator.of(context).pop(AddressType.work),
            ),
            _TypeTile(
              key: const ValueKey<String>('address-type-other'),
              icon: Icons.location_on_rounded,
              label: 'أخرى',
              onTap: () => Navigator.of(context).pop(AddressType.other),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: AppColors.primary),
      title: Text(label),
      trailing: const Icon(Icons.chevron_left_rounded),
      onTap: onTap,
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
