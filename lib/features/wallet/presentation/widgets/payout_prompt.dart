import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../domain/entities/manual_payment.dart';

bool _promptedThisSession = false;

/// Asks new riders/captains where their rewards and withdrawals should go.
///
/// Shown once per session right after signing in, and never again for a user who
/// already saved a wallet number. It can be skipped and completed later from
/// المحفظة → طرق الدفع.
Future<void> maybePromptPayout(
  BuildContext context,
  WidgetRef ref, {
  required bool captain,
}) async {
  if (_promptedThisSession) return;
  _promptedThisSession = true;
  try {
    final PayoutDetails? existing =
        await ref.read(payoutDetailsForProvider(captain).future);
    if (existing != null || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => _PayoutSheet(captain: captain),
    );
  } catch (_) {
    // A missing wallet link must never block the home screen.
  }
}

class _PayoutSheet extends ConsumerStatefulWidget {
  const _PayoutSheet({required this.captain});

  final bool captain;

  @override
  ConsumerState<_PayoutSheet> createState() => _PayoutSheetState();
}

class _PayoutSheetState extends ConsumerState<_PayoutSheet> {
  final TextEditingController _number = TextEditingController();
  CashProvider _provider = CashProvider.vodafoneCash;
  bool _saving = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(walletRepositoryFamilyProvider(widget.captain)).savePayoutDetails(
            PayoutDetails(provider: _provider, number: _number.text.trim()),
          );
      ref.invalidate(payoutDetailsForProvider(widget.captain));
      if (!mounted) return;
      Navigator.of(context).pop();
      showAppSnack(context, 'تم حفظ رقم محفظة المكافآت');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Only the methods the admin enabled are offered here.
    final PaymentSettings settings = ref
            .watch(paymentSettingsForProvider(widget.captain))
            .valueOrNull ??
        const PaymentSettings();
    final List<CashProvider> providers = settings.activeProviders.isEmpty
        ? CashProvider.values
        : settings.activeProviders;
    if (!providers.contains(_provider)) _provider = providers.first;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.lg,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Icon(Icons.account_balance_wallet_rounded, color: AppColors.primaryDark),
              ),
              AppSpacing.w12,
              Expanded(
                child: Text('أين تستلم مكافآتك؟', style: theme.textTheme.titleLarge),
              ),
            ],
          ),
          AppSpacing.h12,
          Text(
            'أضف رقم محفظة فودافون كاش أو اتصالات كاش أو حساب إنستا باي. نستخدمه لتحويل المكافآت والاسترداد ومبالغ السحب، ويمكنك تغييره لاحقًا من المحفظة.',
            style: theme.textTheme.bodySmall,
          ),
          AppSpacing.h16,
          Wrap(
            spacing: 8,
            children: providers
                .map(
                  (CashProvider item) => ChoiceChip(
                    label: Text(item.label),
                    selected: _provider == item,
                    onSelected: (_) => setState(() => _provider = item),
                  ),
                )
                .toList(),
          ),
          AppSpacing.h8,
          TextField(
            controller: _number,
            keyboardType: _provider.isInstaPay
                ? TextInputType.emailAddress
                : TextInputType.phone,
            inputFormatters: _provider.isInstaPay
                ? <TextInputFormatter>[
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9@._-]')),
                    LengthLimitingTextInputFormatter(60),
                  ]
                : <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(11),
                  ],
            decoration: InputDecoration(
              labelText: _provider.fieldLabel,
              hintText: _provider.hint,
              prefixIcon: const Icon(Icons.phone_android_rounded),
            ),
          ),
          AppSpacing.h16,
          AppButton(
            label: 'حفظ رقم المحفظة',
            icon: Icons.check_rounded,
            loading: _saving,
            onPressed: _save,
          ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('لاحقًا'),
          ),
        ],
      ),
    );
  }
}
