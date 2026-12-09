import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rides/presentation/widgets/location_picker_sheet.dart';

/// One saved address: the name the rider gave it, the map label, and — when the
/// rider picked it on the map — the coordinates used to prefill a booking.
class SavedAddress {
  const SavedAddress({required this.label, required this.address, this.lat, this.lng});

  final String label;
  final String address;
  final double? lat;
  final double? lng;

  bool get hasCoordinates => lat != null && lng != null;

  SavedAddress copyWith({String? label, String? address, double? lat, double? lng}) => SavedAddress(
        label: label ?? this.label,
        address: address ?? this.address,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        'address': address,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };

  /// Tolerant: a row written by an older build has no coordinates, and the card
  /// then shows the text only.
  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
        label: json['label']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
        lat: json['lat'] is num ? (json['lat'] as num).toDouble() : null,
        lng: json['lng'] is num ? (json['lng'] as num).toDouble() : null,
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
      if (raw == null || !mounted) return;
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      final List<SavedAddress> stored = decoded
          .map((dynamic item) =>
              SavedAddress.fromJson(Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
      if (!mounted) return;
      // A save that landed while the read was in flight must not be dropped.
      final List<SavedAddress> merged = <SavedAddress>[...stored];
      for (final SavedAddress address in state) {
        final bool known = merged.any((SavedAddress other) =>
            other.label == address.label && other.address == address.address);
        if (!known) merged.add(address);
      }
      state = merged;
    } catch (_) {
      if (mounted && state.isEmpty) state = const <SavedAddress>[];
    }
  }

  /// Adds the address. A second address with the same name replaces the first,
  /// so «المنزل» is one card and never two.
  Future<void> add(SavedAddress address) async {
    if (!mounted) return;
    state = <SavedAddress>[
      for (final SavedAddress other in state)
        if (other.label != address.label) other,
      address,
    ];
    await _persist();
  }

  Future<void> remove(int index) async {
    if (!mounted || index < 0 || index >= state.length) return;
    final List<SavedAddress> next = List<SavedAddress>.of(state)..removeAt(index);
    state = next;
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(state.map((SavedAddress a) => a.toJson()).toList()));
    } catch (_) {
      // The card stays on screen; the next save tries again.
    }
  }
}

final StateNotifierProvider<SavedAddressesController, List<SavedAddress>> savedAddressesProvider =
    StateNotifierProvider<SavedAddressesController, List<SavedAddress>>(
  (ref) => SavedAddressesController(),
);

class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  /// Pick the place on the map first, then name it. A saved address without a
  /// point cannot prefill a booking, so the map is the first step.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'اختر موقع العنوان',
      mode: LocationPickerMode.any,
    );
    if (place == null || !context.mounted) return;

    final String? label = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => const _LabelDialog(),
    );
    if (label == null || !context.mounted) return;

    await ref.read(savedAddressesProvider.notifier).add(
          SavedAddress(label: label, address: place.label, lat: place.lat, lng: place.lng),
        );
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
              itemBuilder: (BuildContext context, int index) => AppCard(
                key: ValueKey<String>('saved-address-$index'),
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
                          if (addresses[index].hasCoordinates)
                            Text(
                              '${addresses[index].lat!.toStringAsFixed(5)}, '
                              '${addresses[index].lng!.toStringAsFixed(5)}',
                              textDirection: TextDirection.ltr,
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey<String>('saved-address-delete-$index'),
                      onPressed: () => ref.read(savedAddressesProvider.notifier).remove(index),
                      icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Asks for the card name: the two labels riders use most, plus a free field.
class _LabelDialog extends StatefulWidget {
  const _LabelDialog();

  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  final TextEditingController _label = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _label.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'أدخل اسم العنوان');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اسم العنوان'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Wrap(
            spacing: AppSpacing.s8,
            children: <Widget>[
              ActionChip(
                key: const ValueKey<String>('saved-address-label-home'),
                label: const Text('المنزل'),
                onPressed: () => Navigator.of(context).pop('المنزل'),
              ),
              ActionChip(
                key: const ValueKey<String>('saved-address-label-work'),
                label: const Text('العمل'),
                onPressed: () => Navigator.of(context).pop('العمل'),
              ),
            ],
          ),
          AppSpacing.h12,
          TextField(
            key: const ValueKey<String>('saved-address-label-field'),
            controller: _label,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(labelText: 'اسم مخصص (بيت، عمل...)'),
          ),
          if (_error != null) ...<Widget>[
            AppSpacing.h8,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _error!,
                key: const ValueKey<String>('saved-address-label-error'),
                style: AppTextStyles.caption11(AppColors.danger),
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('saved-address-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('saved-address-save'),
          onPressed: _save,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
