import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_ar_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/presentation/providers/auth_controller.dart'
    show currentUserProvider;
import '../data/contact_phones_store.dart';
import '../domain/entities/contact_phone.dart';

String _copy(String key) => kArabicStrings[key] ?? key;

/// «أرقامي» — the numbers a driver may call about an order.
///
/// The login number sits at the top, read-only: the OTP flow signs in with it,
/// and nothing on this screen can rename or remove it. Everything below it is a
/// contact number the rider adds, and the checkout lets him pick which one the
/// driver calls for a given order.
class MyNumbersScreen extends ConsumerWidget {
  const MyNumbersScreen({super.key});

  static const String screenKey = 'my-numbers-screen';

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final List<ContactPhone> phones =
        ref.read(contactPhonesProvider.notifier).all;
    if (phones.length > ContactPhone.maxExtraNumbers) {
      showAppSnack(context, _copy('myNumbersLimit'));
      return;
    }
    final ({String label, String number})? entry =
        await showModalBottomSheet<({String label, String number})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext context) => const _NumberSheet(),
    );
    if (entry == null || !context.mounted) return;
    final PhoneBookWrite result = await ref
        .read(contactPhonesProvider.notifier)
        .add(label: entry.label, number: entry.number);
    if (!context.mounted) return;
    switch (result) {
      case PhoneBookWrite.saved:
        showAppSnack(context, _copy('myNumbersSaved'));
      case PhoneBookWrite.duplicate:
        showAppSnack(context, _copy('myNumbersDuplicate'), error: true);
      case PhoneBookWrite.limitReached:
        showAppSnack(context, _copy('myNumbersLimit'), error: true);
      case PhoneBookWrite.invalid:
        showAppSnack(context, _copy('myNumbersInvalid'), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(contactPhonesProvider);
    final List<ContactPhone> phones =
        ref.read(contactPhonesProvider.notifier).all;
    final bool signedIn = ref.watch(currentUserProvider) != null;
    final List<ContactPhone> extras =
        phones.where((ContactPhone phone) => !phone.isPrimary).toList();

    return Scaffold(
      key: const ValueKey<String>(MyNumbersScreen.screenKey),
      appBar: AppPageBar(title: _copy('myNumbersTitle')),
      floatingActionButton:
          signedIn && extras.length < ContactPhone.maxExtraNumbers
              ? FloatingActionButton.extended(
                  key: const ValueKey<String>('my-numbers-add'),
                  onPressed: () => _add(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(_copy('myNumbersAdd')),
                )
              : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          96,
        ),
        children: <Widget>[
          if (!signedIn)
            AppCard(
              key: const ValueKey<String>('my-numbers-guest'),
              child: Text(
                _copy('checkoutSignInToOrder'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ),
          for (final ContactPhone phone in phones) ...<Widget>[
            AppCard(
              key: ValueKey<String>('my-numbers-${phone.id}'),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    phone.isPrimary
                        ? Icons.verified_user_outlined
                        : Icons.phone_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  AppSpacing.w12,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          phone.label,
                          style:
                              AppTextStyles.body13Strong(AppColors.textPrimary),
                        ),
                        AppSpacing.h4,
                        Text(phone.number,
                            style:
                                AppTextStyles.body13(AppColors.textSecondary)),
                        if (phone.isPrimary) ...<Widget>[
                          AppSpacing.h4,
                          Text(
                            _copy('myNumbersPrimaryNote'),
                            style:
                                AppTextStyles.micro9(AppColors.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!phone.isPrimary)
                    IconButton(
                      key: ValueKey<String>('my-numbers-delete-${phone.id}'),
                      onPressed: () => ref
                          .read(contactPhonesProvider.notifier)
                          .remove(phone.id),
                      icon: Icon(Icons.delete_outline_rounded,
                          color: AppColors.danger),
                    ),
                ],
              ),
            ),
            AppSpacing.h8,
          ],
          if (extras.isEmpty) ...<Widget>[
            AppSpacing.h8,
            StateViews.empty(
              title: _copy('myNumbersEmpty'),
              message: _copy('myNumbersEmptyBody'),
              icon: Icons.phone_outlined,
            ),
          ],
        ],
      ),
    );
  }
}

/// The add form: a name for the number and the number itself.
class _NumberSheet extends StatefulWidget {
  const _NumberSheet();

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  final TextEditingController _label = TextEditingController();
  final TextEditingController _number = TextEditingController();
  String? _labelError;
  String? _numberError;

  @override
  void dispose() {
    _label.dispose();
    _number.dispose();
    super.dispose();
  }

  void _save() {
    final String label = _label.text.trim();
    final String number = ContactPhone.normalise(_number.text);
    final String? labelError = ContactPhone.validateLabel(label);
    final String? numberError = ContactPhone.validateNumber(number);
    setState(() {
      _labelError = labelError;
      _numberError = numberError;
    });
    if (labelError != null || numberError != null) return;
    Navigator.of(context).pop((label: label, number: number));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: AppSpacing.sheet,
          children: <Widget>[
            Text(_copy('myNumbersAdd'),
                style: AppTextStyles.h3(AppColors.textPrimary)),
            AppSpacing.h12,
            Wrap(
              spacing: AppSpacing.s8,
              runSpacing: AppSpacing.s8,
              children: <Widget>[
                for (final String preset in ContactPhone.labelPresets)
                  ChoiceChip(
                    key: ValueKey<String>('my-numbers-label-$preset'),
                    label: Text(preset),
                    selected: _label.text.trim() == preset,
                    onSelected: (_) => setState(() {
                      _label.text = preset;
                      _labelError = null;
                    }),
                  ),
              ],
            ),
            AppSpacing.h12,
            AppTextField(
              controller: _label,
              label: _copy('myNumbersLabelField'),
              fieldKey: const ValueKey<String>('my-numbers-label'),
              maxLength: 24,
              onChanged: (_) => setState(() => _labelError = null),
            ),
            if (_labelError != null) _error(_labelError!),
            AppSpacing.h12,
            AppTextField(
              controller: _number,
              label: _copy('myNumbersNumberField'),
              hint: '01012345678',
              keyboardType: TextInputType.phone,
              fieldKey: const ValueKey<String>('my-numbers-number'),
              onChanged: (_) => setState(() => _numberError = null),
            ),
            if (_numberError != null) _error(_numberError!),
            AppSpacing.h16,
            PrimaryButton(
              key: const ValueKey<String>('my-numbers-save'),
              label: _copy('myNumbersSave'),
              icon: Icons.check_rounded,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _error(String message) => Padding(
        padding: const EdgeInsetsDirectional.only(
            top: AppSpacing.s4, start: AppSpacing.s4),
        child: Text(message, style: AppTextStyles.caption11(AppColors.danger)),
      );
}
