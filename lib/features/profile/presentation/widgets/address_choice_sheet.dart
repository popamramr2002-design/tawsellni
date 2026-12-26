import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../data/address_book_store.dart';
import '../../domain/entities/delivery_address.dart';
import 'address_form_sheet.dart';
import '../../../../core/l10n/app_ar_strings.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// A sentence that carries the address limit: the number comes from the panel
/// (`DeliveryAddress.maxAddresses`), never from a literal in this file.
String _copyLimit(String key) =>
    _copy(key).replaceAll('{n}', '${DeliveryAddress.maxAddresses}');

/// Opens the rider's address list and returns the one he picked, or `null`.
///
/// The row is the label first and the written address under it: a person
/// recognises «البيت» before he reads a street. Adding a new address from here
/// opens the form on top of the sheet and returns the address that was saved, so
/// the caller (a checkout, usually) selects it without losing the cart.
Future<DeliveryAddress?> showAddressChoiceSheet(BuildContext context) =>
    showModalBottomSheet<DeliveryAddress>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) => const AddressChoiceSheet(),
    );

/// The list shown at checkout and from the profile.
class AddressChoiceSheet extends ConsumerWidget {
  const AddressChoiceSheet({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final DeliveryAddress? saved = await showAddressFormSheet(context);
    if (saved == null || !context.mounted) return;
    // The provider already holds it; hand the new address back as the choice.
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<DeliveryAddress> addresses = ref.watch(addressBookProvider);
    final ThemeData theme = Theme.of(context);
    final bool atLimit = addresses.length >= DeliveryAddress.maxAddresses;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(_copy('addressChoiceTitle'), style: theme.textTheme.titleLarge),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16,
                  AppSpacing.s8,
                  AppSpacing.s16,
                  AppSpacing.s16,
                ),
                children: <Widget>[
                  if (addresses.isEmpty)
                    AppCard(
                      key: const ValueKey<String>('address-choice-empty'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(_copy('addressEmptyTitle'), style: AppTextStyles.h4(AppColors.textPrimary)),
                          AppSpacing.h4,
                          Text(
                            _copy('addressEmptyBody'),
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final DeliveryAddress address in addresses) ...<Widget>[
                      AppCard(
                        key: ValueKey<String>('address-choice-${address.id}'),
                        onTap: () => Navigator.of(context).pop(address),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Icon(Icons.location_on_rounded, color: AppColors.primary, size: 20),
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
                                          style: AppTextStyles.body13Strong(AppColors.textPrimary),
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
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            _copy('addressDefaultBadge'),
                                            style: AppTextStyles.micro9(AppColors.primaryDark),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  AppSpacing.h4,
                                  Text(
                                    address.oneLine,
                                    style: AppTextStyles.caption11(AppColors.textSecondary),
                                  ),
                                  if (address.phone.isNotEmpty) ...<Widget>[
                                    AppSpacing.h4,
                                    Text(
                                      '${_copy('addressCallPrefix')}${address.phone}',
                                      style: AppTextStyles.micro9(AppColors.textSecondary),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.h8,
                    ],
                  AppSpacing.h8,
                  OutlinedButton.icon(
                    key: const ValueKey<String>('address-choice-add'),
                    onPressed: atLimit ? null : () => _add(context, ref),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: Text(_copy('addressAdd')),
                  ),
                  if (atLimit) ...<Widget>[
                    AppSpacing.h8,
                    Text(
                      _copyLimit('addressLimitNote'),
                      key: const ValueKey<String>('address-choice-limit'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
