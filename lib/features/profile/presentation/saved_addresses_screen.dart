import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rides/domain/entities/ride_models.dart';
import '../../rides/presentation/widgets/location_picker_sheet.dart';
import '../../auth/presentation/providers/auth_controller.dart' show currentUserProvider;
import '../data/saved_addresses_store.dart';

// Kept for code that still imports the model and the provider from this file.
export '../data/saved_addresses_store.dart' show SavedAddress, savedAddressesProvider;

class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  /// Pick the place on the map first, then name it. The map gives the
  /// coordinates that prefill a booking later.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: 'اختر موقع العنوان',
      mode: LocationPickerMode.any,
    );
    if (place == null || !context.mounted) return;

    final ({String label, String notes})? details = await showDialog<({String label, String notes})>(
      context: context,
      builder: (BuildContext dialogContext) => const _LabelDialog(),
    );
    if (details == null || !context.mounted) return;

    final String? userId = ref.read(currentUserProvider)?.id;
    await ref.read(savedAddressesProvider(userId).notifier).add(
          SavedAddress(
            label: details.label,
            address: place.label,
            lat: place.lat,
            lng: place.lng,
            notes: details.notes.trim().isEmpty ? null : details.notes.trim(),
          ),
        );
    if (context.mounted) showAppSnack(context, 'تم حفظ العنوان');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? userId = ref.watch(currentUserProvider)?.id;
    final List<SavedAddress> addresses = ref.watch(savedAddressesProvider(userId));
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: const AppPageBar(title: 'العناوين المحفوظة'),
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
                          if ((addresses[index].notes ?? '').isNotEmpty)
                            Text(
                              addresses[index].notes!,
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey<String>('saved-address-delete-$index'),
                      onPressed: () {
                        final String? userId = ref.read(currentUserProvider)?.id;
                        ref.read(savedAddressesProvider(userId).notifier).remove(index);
                      },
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
  final TextEditingController _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _label.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'أدخل اسم العنوان');
      return;
    }
    Navigator.of(context).pop((label: name, notes: _notes.text));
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
                onPressed: () => Navigator.of(context).pop((label: 'المنزل', notes: '')),
              ),
              ActionChip(
                key: const ValueKey<String>('saved-address-label-work'),
                label: const Text('العمل'),
                onPressed: () => Navigator.of(context).pop((label: 'العمل', notes: '')),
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
          AppSpacing.h8,
          TextField(
            key: const ValueKey<String>('saved-address-notes-field'),
            controller: _notes,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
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
