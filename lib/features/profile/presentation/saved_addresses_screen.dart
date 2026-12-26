import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/page_bar.dart';
import '../data/address_book_store.dart';
import '../domain/entities/delivery_address.dart';
import 'widgets/address_form_sheet.dart';

// Kept for code that still imports the ride picker's model from this file.
export '../data/saved_addresses_store.dart'
    show SavedAddress, savedAddressesProvider;

/// Arabic copy, read from the generated string map (no new i18n literals).
String _copy(String key) => kArabicStrings[key] ?? key;

/// The address book: up to three addresses, each with the label the checkout
/// list shows first and the written address under it.
///
/// Every row can be edited, made the default, or deleted. Deleting the last one
/// is allowed — an empty book is a state the checkout explains, not a crash —
/// and the default always lands on one remaining address when there is one.
class SavedAddressesScreen extends ConsumerWidget {
  const SavedAddressesScreen({super.key});

  Future<void> _add(BuildContext context) async {
    await showAddressFormSheet(context);
  }

  Future<void> _edit(BuildContext context, DeliveryAddress address) async {
    await showAddressFormSheet(context, existing: address);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<DeliveryAddress> addresses = ref.watch(addressBookProvider);
    final ThemeData theme = Theme.of(context);
    final bool atLimit = addresses.length >= DeliveryAddress.maxAddresses;

    return Scaffold(
      appBar: AppPageBar(title: _copy('addressBookTitle')),
      // With an empty book the empty state carries the action, so the same
      // button is not offered twice on one screen.
      floatingActionButton: atLimit || addresses.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey<String>('address-book-add'),
              onPressed: () => _add(context),
              icon: const Icon(Icons.add_location_alt_rounded),
              label: Text(_copy('addressBookAdd')),
            ),
      body: Column(
        children: <Widget>[
          // The account copy can be behind the device copy; when it is, the
          // screen says so instead of showing a list a reinstall would lose.
          _SyncBanner(sync: ref.read(addressBookProvider.notifier).syncProblem),
          Expanded(
            child: addresses.isEmpty
                ? StateViews.empty(
              title: _copy('addressBookEmptyTitle'),
              message: _copy('addressBookEmptyBody'),
              icon: Icons.bookmark_border_rounded,
              actionLabel: _copy('addressBookAdd'),
              onAction: () => _add(context),
            )
                : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                96,
              ),
              itemCount: addresses.length,
              separatorBuilder: (_, __) => AppSpacing.h8,
              itemBuilder: (BuildContext context, int index) {
                final DeliveryAddress address = addresses[index];
                return AppCard(
                  key: ValueKey<String>('saved-address-${address.id}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(Icons.location_on_rounded,
                              color: AppColors.primary),
                          AppSpacing.w12,
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        address.label,
                                        style: theme.textTheme.titleSmall,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (address.isDefault) ...<Widget>[
                                      AppSpacing.w8,
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.s6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.tint,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          _copy('addressDefaultBadge'),
                                          style: AppTextStyles.micro9(
                                              AppColors.primaryDark),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                AppSpacing.h4,
                                Text(address.oneLine,
                                    style: theme.textTheme.bodySmall),
                                if (address.phone.isNotEmpty) ...<Widget>[
                                  AppSpacing.h4,
                                  Text(
                                    '${_copy('addressCallPrefix')}${address.phone}',
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      AppSpacing.h8,
                      Wrap(
                        spacing: AppSpacing.s8,
                        runSpacing: AppSpacing.s8,
                        children: <Widget>[
                          if (!address.isDefault)
                            TextButton.icon(
                              key: ValueKey<String>(
                                  'saved-address-default-${address.id}'),
                              onPressed: () => ref
                                  .read(addressBookProvider.notifier)
                                  .makeDefault(address.id),
                              icon: const Icon(Icons.star_border_rounded,
                                  size: 18),
                              label: Text(_copy('addressBookMakeDefault')),
                            ),
                          TextButton.icon(
                            key: ValueKey<String>(
                                'saved-address-edit-${address.id}'),
                            onPressed: () => _edit(context, address),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(_copy('addressFormTitleEdit')),
                          ),
                          TextButton.icon(
                            key: ValueKey<String>(
                                'saved-address-delete-${address.id}'),
                            onPressed: () async {
                              await ref
                                  .read(addressBookProvider.notifier)
                                  .remove(address.id);
                              if (context.mounted) {
                                showAppSnack(
                                    context, _copy('addressBookDeleted'));
                              }
                            },
                            icon: Icon(Icons.delete_outline_rounded,
                                color: AppColors.danger),
                            label: Text(
                              _copy('addressBookDelete'),
                              style: AppTextStyles.caption11(AppColors.danger),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// «العنوان على جهازك ولسه ما وصلش لحسابك».
///
/// A sync that failed used to look exactly like one that worked. While the
/// account copy is behind, the screen says so; the store retries on the next
/// open, and the device copy keeps the address either way.
class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.sync});

  final ValueNotifier<bool> sync;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: sync,
      builder: (BuildContext context, bool pending, Widget? child) {
        if (!pending) return const SizedBox.shrink();
        return Container(
          key: const ValueKey<String>('address-sync-pending'),
          width: double.infinity,
          color: AppColors.warning.withValues(alpha: 0.12),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.s8,
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.cloud_off_rounded,
                  size: 16, color: AppColors.warning),
              const SizedBox(width: AppSpacing.s8),
              Expanded(
                child: Text(
                  _copy('addressSyncPending'),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Guard used by the profile screen when location services are unavailable.
String describeLocationError(Object error) => AppErrors.message(error);
