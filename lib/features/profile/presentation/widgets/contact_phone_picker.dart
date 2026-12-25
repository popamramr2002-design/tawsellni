import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_ar_strings.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../data/contact_phones_store.dart';
import '../../domain/entities/contact_phone.dart';

String _copy(String key) => kArabicStrings[key] ?? key;

/// Which of the account's numbers the driver calls about this order.
///
/// One widget for both checkouts: the grocery order and the kitchen order carry
/// the same contact number, so there is one place that offers it and one place
/// that can be wrong. The chosen number is written onto the order's address, not
/// onto the account — a rider can send one order to his work number and the next
/// to his home one without editing either.
class ContactPhonePicker extends ConsumerWidget {
  const ContactPhonePicker({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  /// The number currently on the draft; empty when none is chosen yet.
  final String selected;

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(contactPhonesProvider);
    final List<ContactPhone> phones =
        ref.read(contactPhonesProvider.notifier).all;
    if (phones.isEmpty) {
      return AppCard(
        key: const ValueKey<String>('checkout-phone-card'),
        child: Text(
          _copy('checkoutNoPhone'),
          style: AppTextStyles.caption11(AppColors.danger),
        ),
      );
    }
    return AppCard(
      key: const ValueKey<String>('checkout-phone-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(_copy('addressFormPhoneHeading'),
              style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s8,
            children: <Widget>[
              for (final ContactPhone phone in phones)
                ChoiceChip(
                  key: ValueKey<String>('checkout-phone-${phone.number}'),
                  label: Text('${phone.label} · ${phone.displayNumber}'),
                  selected: selected == phone.number,
                  onSelected: (_) => onSelected(phone.number),
                ),
            ],
          ),
          // Where the numbers come from, and how to change them. The chips are
          // a choice among numbers that already exist; without this line the
          // screen reads as a field that will not accept typing.
          AppSpacing.h8,
          InkWell(
            key: const ValueKey<String>('checkout-phone-edit'),
            onTap: () => context.push(AppRoutes.myNumbers),
            borderRadius: AppRadius.smAll,
            // A tap target, not an `EdgeInsets`: the design guard reads any
            // number inside one as a raw spacing value, and this line is the
            // only thing in the file that would need it.
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: AppControl.tapTarget),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Flexible, because the line is long in Arabic and a Row that
                  // cannot shrink overflows the card on a narrow phone.
                  Flexible(
                    child: Text(
                      _copy('contactPhoneFromMine'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption11(AppColors.primary),
                    ),
                  ),
                  AppSpacing.w4,
                  Icon(Icons.edit_outlined,
                      size: AppControl.chipIcon, color: AppColors.primary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
