import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/manual_payment.dart';
import '../domain/entities/wallet_models.dart';

/// Withdraw wallet balance to the user's Vodafone/Etisalat Cash number or
/// InstaPay account. The request is reviewed by an admin; the balance is debited
/// on approval.
class WithdrawScreen extends ConsumerStatefulWidget {
  const WithdrawScreen({super.key, this.captain = false});

  final bool captain;

  @override
  ConsumerState<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends ConsumerState<WithdrawScreen> {
  final TextEditingController _amount = TextEditingController();
  String _numberText = '';
  bool _prefilled = false;
  CashProvider? _provider;
  bool _submitting = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _submit(PaymentSettings settings, CashProvider provider, double balance) async {
    final double? amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      showAppSnack(context, 'اكتب مبلغ السحب', error: true);
      return;
    }
    if (amount > balance) {
      showAppSnack(context, 'المبلغ أكبر من رصيدك المتاح', error: true);
      return;
    }
    if (amount < settings.minWithdrawal) {
      showAppSnack(
        context,
        'الحد الأدنى للسحب ${Money.format(settings.minWithdrawal)}',
        error: true,
      );
      return;
    }
    final String number = _numberText.trim();
    if (number.isEmpty) {
      showAppSnack(context, 'أدخل ${provider.fieldLabel}', error: true);
      return;
    }
    final String? invalid = PayoutDetails.validate(provider, number);
    if (invalid != null) {
      showAppSnack(context, invalid, error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref.read(walletRepositoryFamilyProvider(widget.captain)).submitWithdrawal(
            provider: provider,
            accountNumber: _numberText.trim(),
            amount: amount,
          );
      if (!mounted) return;
      ref.invalidate(withdrawalsForProvider(widget.captain));
      ref.invalidate(topUpsForProvider(widget.captain));
      showAppSnack(context, 'تم إرسال طلب السحب. سيُخصم الرصيد بعد اعتماد الإدارة.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<PaymentSettings> settingsAsync =
        ref.watch(paymentSettingsForProvider(widget.captain));
    final AsyncValue<WalletSummary> summaryAsync = ref.watch(walletSummaryForProvider(widget.captain));
    final PayoutDetails? payout =
        ref.watch(payoutDetailsForProvider(widget.captain)).valueOrNull;
    if (!_prefilled && payout != null) {
      _prefilled = true;
      _numberText = payout.number;
      _provider ??= payout.provider;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('سحب من المحفظة')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(paymentSettingsForProvider(widget.captain)),
        ),
        data: (PaymentSettings settings) {
          // Available, not gross: money already requested is not available a
          // second time. The balance itself is debited on admin approval.
          final double balance = summaryAsync.valueOrNull?.available ?? 0;
          final List<CashProvider> providers = settings.activeProviders;
          if (providers.isEmpty) {
            return StateViews.empty(
              title: 'السحب غير متاح',
              message: 'لم تفعّل الإدارة أي محفظة كاش حاليًا.',
              icon: Icons.account_balance_outlined,
            );
          }
          final CashProvider provider = _provider ?? providers.first;
          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  gradient: AppColors.headerGradient,
                  borderRadius: AppRadius.lgAll,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'الرصيد المتاح للسحب',
                      style: TextStyle(fontFamily: AppTextStyles.fontFamily, color: Colors.white70, fontSize: 12),
                    ),
                    AppSpacing.h8,
                    Text(
                      Money.format(balance),
                      style: const TextStyle(
                        fontFamily: AppTextStyles.fontFamily,
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'محفظة الاستلام', subtitle: 'أين نرسل المبلغ؟'),
              Wrap(
                spacing: 8,
                children: providers
                    .map(
                      (CashProvider item) => ChoiceChip(
                        label: Text(item.label),
                        selected: item == provider,
                        onSelected: (_) => setState(() => _provider = item),
                      ),
                    )
                    .toList(),
              ),
              AppSpacing.h12,
              TextFormField(
                key: const ValueKey<String>('withdraw-number'),
                initialValue: _numberText,
                onChanged: (String value) => _numberText = value,
                keyboardType: provider.isInstaPay
                    ? TextInputType.emailAddress
                    : TextInputType.phone,
                inputFormatters: provider.isInstaPay
                    ? <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9@._-]')),
                        LengthLimitingTextInputFormatter(60),
                      ]
                    : <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                decoration: InputDecoration(
                  labelText: provider.fieldLabel,
                  prefixIcon: const Icon(Icons.phone_android_rounded),
                  hintText: provider.hint,
                  helperText: 'تأكد أن الحساب مفعّل ويستقبل التحويلات',
                ),
              ),
              AppSpacing.h12,
              TextField(
                key: const ValueKey<String>('withdraw-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: 'مبلغ السحب',
                  prefixIcon: const Icon(Icons.payments_outlined),
                  suffixText: 'ج.م',
                  helperText: 'الحد الأدنى ${Money.format(settings.minWithdrawal)}',
                ),
              ),
              AppSpacing.h24,
              AppButton(
                label: 'إرسال طلب السحب',
                icon: Icons.send_rounded,
                loading: _submitting,
                onPressed: () => _submit(settings, provider, balance),
              ),
              AppSpacing.h12,
              Row(
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      'تُراجع الإدارة الطلب قبل التحويل. مدة التنفيذ حتى 24 ساعة عمل، ويُخصم المبلغ من رصيدك عند الاعتماد.',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
