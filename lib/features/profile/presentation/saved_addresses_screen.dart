import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/saved_places_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rides/presentation/widgets/location_picker_sheet.dart';

/// One shortcut the rider keeps: a name («المنزل»، «العمل»…) plus the point the
/// map returned. `lat`/`lng` are nullable only so an entry written by an older
/// build still loads.
class SavedAddress {
  const SavedAddress({
    required this.label,
    required this.address,
    this.lat,
    this.lng,
  });

  final String label;
  final String address;
  final double? lat;
  final double? lng;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        'address': address,
        'lat': lat,
        'lng': lng,
      };

  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
        label: json['label']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
      );

  /// «المنزل» can move: a second save with the same name replaces the first.
  SavedAddress copyWith({String? label, String? address, double? lat, double? lng}) =>
      SavedAddress(
        label: label ?? this.label,
        address: address ?? this.address,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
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
      if (raw == null || raw.isEmpty) return;
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      final List<SavedAddress> stored = decoded
          .map((dynamic item) =>
              SavedAddress.fromJson(Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
      // A place saved while this read was in flight must survive it.
      state = <SavedAddress>[...stored, ...state];
    } catch (_) {
      // A corrupt entry or no plugin: keep whatever is already in memory.
    }
  }

  Future<void> add(SavedAddress address) async {
    final List<SavedAddress> next = <SavedAddress>[
      address,
      ...state.where((SavedAddress a) => a.label != address.label),
    ];
    state = next;
    await _persist();
  }

  Future<void> remove(int index) async {
    if (index < 0 || index >= state.length) return;
    final List<SavedAddress> next = List<SavedAddress>.of(state)..removeAt(index);
    state = next;
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(state.map((SavedAddress a) => a.toJson()).toList()));
    } catch (_) {
      // Storage unavailable: the list still shows for this session.
    }
  }
}

final StateNotifierProvider<SavedAddressesController, List<SavedAddress>> savedAddressesProvider =
    StateNotifierProvider<SavedAddressesController, List<SavedAddress>>(
  (ref) => SavedAddressesController(),
);

class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  static const String screenKey = 'saved-addresses-screen';

  /// Two steps, in this order: pick the point on the map, then name it. The
  /// name is the card and the coordinate is what the next booking reuses, so a
  /// save stores both — nothing closes on an empty name.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'اختر موقع العنوان',
      mode: LocationPickerMode.any,
    );
    if (place == null || !context.mounted) return;

    final String? label = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => _LabelDialog(address: place.label),
    );
    if (label == null || !context.mounted) return;

    await ref.read(savedAddressesProvider.notifier).add(
          SavedAddress(
            label: label,
            address: place.label,
            lat: place.lat,
            lng: place.lng,
          ),
        );
    if (context.mounted) showAppSnack(context, 'تم حفظ $label');
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, int index) async {
    final List<SavedAddress> before = ref.read(savedAddressesProvider);
    if (index < 0 || index >= before.length) return;
    final String label = before[index].label;
    await ref.read(savedAddressesProvider.notifier).remove(index);
    if (context.mounted) showAppSnack(context, 'تم حذف $label');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<SavedAddress> addresses = ref.watch(savedAddressesProvider);

    return Scaffold(
      key: const ValueKey<String>(SavedAddressesScreen.screenKey),
      appBar: AppBar(title: const Text('العناوين المحفوظة')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('إضافة'),
      ),
      body: addresses.isEmpty
          ? StateViews.empty(
              title: 'لا توجد عناوين محفوظة',
              message: 'حدد بيتك ومكان عملك على الخريطة لتسريع طلبك في المرات القادمة.',
              icon: Icons.bookmark_border_rounded,
              actionLabel: 'إضافة عنوان',
              onAction: () => _add(context, ref),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, AppSpacing.md, 96),
              itemCount: addresses.length,
              separatorBuilder: (_, __) => AppSpacing.h8,
              itemBuilder: (BuildContext context, int index) => AppCard(
                key: ValueKey<String>('saved-address-$index'),
                child: Row(
                  children: <Widget>[
                    Icon(_iconOf(addresses[index].label), color: AppColors.primary),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(addresses[index].label, style: AppTextStyles.h4(AppColors.textPrimary)),
                          const SizedBox(height: 2),
                          Text(
                            _subtitleOf(addresses[index]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey<String>('saved-address-delete-$index'),
                      tooltip: 'حذف',
                      onPressed: () => _remove(context, ref, index),
                      icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  IconData _iconOf(String label) {
    if (label == SavedPlacesService.homeLabel) return Icons.home_rounded;
    if (label == SavedPlacesService.workLabel) return Icons.work_rounded;
    return Icons.location_on_rounded;
  }

  String _subtitleOf(SavedAddress place) {
    final String address = place.address.trim();
    if (address.isNotEmpty) return address;
    final double? lat = place.lat;
    final double? lng = place.lng;
    if (lat == null || lng == null) return 'بدون إحداثيات';
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }
}

/// Names the picked point. «المنزل» and «العمل» are one tap; anything else is
/// typed, and an empty name never closes the dialog.
class _LabelDialog extends StatefulWidget {
  const _LabelDialog({required this.address});

  final String address;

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

  void _quick(String value) {
    setState(() {
      _label.text = value;
      _error = null;
    });
  }

  void _submit() {
    final String value = _label.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'اكتب اسم العنوان (بيت، عمل…)');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('اسم العنوان'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            widget.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h12,
          Wrap(
            spacing: AppSpacing.s8,
            children: <Widget>[
              ActionChip(
                key: const ValueKey<String>('saved-address-label-home'),
                label: const Text('المنزل'),
                onPressed: () => _quick(SavedPlacesService.homeLabel),
              ),
              ActionChip(
                key: const ValueKey<String>('saved-address-label-work'),
                label: const Text('العمل'),
                onPressed: () => _quick(SavedPlacesService.workLabel),
              ),
            ],
          ),
          AppSpacing.h12,
          TextField(
            key: const ValueKey<String>('saved-address-label-field'),
            controller: _label,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'الاسم',
              hintText: 'بيت العائلة، النادي…',
            ),
          ),
          if (_error != null) ...<Widget>[
            AppSpacing.h8,
            Text(
              _error!,
              key: const ValueKey<String>('saved-address-label-error'),
              style: AppTextStyles.caption11(AppColors.danger),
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
          onPressed: _submit,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
