import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/environment.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/services/saved_places_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rides/presentation/widgets/location_picker_sheet.dart';

/// Legacy device-only shortcut (label + free text, no coordinates).
///
/// Kept so older callers keep compiling; the screen below stores through
/// [SavedPlacesService], which also keeps `lat`/`lng` and syncs to
/// `public.saved_places` for a signed-in rider.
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
      final List<SavedAddress> stored = decoded
          .map((dynamic item) =>
              SavedAddress.fromJson(Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
      // A place added while the read was in flight must survive it.
      state = <SavedAddress>[...stored, ...state];
    } catch (_) {
      // Keep whatever is already in memory.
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

/// Server-backed saved places: `saved_places` when a rider is signed in, the
/// device cache otherwise (demo mode, offline).
final Provider<SavedPlacesService> savedPlacesServiceProvider =
    Provider<SavedPlacesService>((Ref ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      client == null ||
      userId == null) {
    return const SavedPlacesService();
  }
  return SavedPlacesService(client: client, userId: userId);
});

/// The list the screen renders. Every write returns the new list, so the cards
/// appear as soon as the store accepted the place.
class SavedPlacesController extends AsyncNotifier<List<SavedPlace>> {
  @override
  Future<List<SavedPlace>> build() => ref.watch(savedPlacesServiceProvider).load();

  Future<void> add(SavedPlace place) async {
    final List<SavedPlace> next = await ref.read(savedPlacesServiceProvider).upsert(place);
    state = AsyncData<List<SavedPlace>>(next);
  }

  Future<void> remove(String label) async {
    final List<SavedPlace> next = await ref.read(savedPlacesServiceProvider).remove(label);
    state = AsyncData<List<SavedPlace>>(next);
  }
}

final AsyncNotifierProvider<SavedPlacesController, List<SavedPlace>> savedPlacesProvider =
    AsyncNotifierProvider<SavedPlacesController, List<SavedPlace>>(SavedPlacesController.new);

class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  static const String screenKey = 'saved-addresses-screen';

  /// Two steps, in this order: pick the point on the map, then name it.
  /// The name is what makes the card («المنزل»، «العمل»…) and the coordinate
  /// is what makes the next booking faster, so both are stored.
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

    try {
      await ref.read(savedPlacesProvider.notifier).add(
            SavedPlace(label: label, lat: place.lat, lng: place.lng, address: place.label),
          );
      if (context.mounted) showAppSnack(context, 'تم حفظ $label');
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String label) async {
    try {
      await ref.read(savedPlacesProvider.notifier).remove(label);
      if (context.mounted) showAppSnack(context, 'تم حذف $label');
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SavedPlace>> places = ref.watch(savedPlacesProvider);

    return Scaffold(
      key: const ValueKey<String>(SavedAddressesScreen.screenKey),
      appBar: AppBar(title: const Text('العناوين المحفوظة')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('إضافة'),
      ),
      body: places.when(
        loading: () => StateViews.loading(label: 'جارٍ تحميل العناوين…'),
        error: (Object error, _) => Center(
          child: ErrorView(
            message: AppErrors.message(error),
            onRetry: () => ref.invalidate(savedPlacesProvider),
          ),
        ),
        data: (List<SavedPlace> list) => list.isEmpty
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
                itemCount: list.length,
                separatorBuilder: (_, __) => AppSpacing.h8,
                itemBuilder: (BuildContext context, int index) => AppCard(
                  key: ValueKey<String>('saved-place-${list[index].label}'),
                  child: Row(
                    children: <Widget>[
                      Icon(_iconOf(list[index].label), color: AppColors.primary),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(list[index].label, style: AppTextStyles.h4(AppColors.textPrimary)),
                            const SizedBox(height: 2),
                            Text(
                              _subtitleOf(list[index]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: ValueKey<String>('saved-place-delete-${list[index].label}'),
                        tooltip: 'حذف',
                        onPressed: () => _remove(context, ref, list[index].label),
                        icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                      ),
                    ],
                  ),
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

  String _subtitleOf(SavedPlace place) {
    final String address = place.address.trim();
    if (address.isNotEmpty) return address;
    return '${place.lat.toStringAsFixed(5)}, ${place.lng.toStringAsFixed(5)}';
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
                key: const ValueKey<String>('saved-place-label-home'),
                label: const Text('المنزل'),
                onPressed: () => _quick(SavedPlacesService.homeLabel),
              ),
              ActionChip(
                key: const ValueKey<String>('saved-place-label-work'),
                label: const Text('العمل'),
                onPressed: () => _quick(SavedPlacesService.workLabel),
              ),
            ],
          ),
          AppSpacing.h12,
          TextField(
            key: const ValueKey<String>('saved-place-label-field'),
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
              key: const ValueKey<String>('saved-place-label-error'),
              style: AppTextStyles.caption11(AppColors.danger),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('saved-place-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('saved-place-save'),
          onPressed: _submit,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
