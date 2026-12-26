import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../wallet/domain/entities/manual_payment.dart';
import '../../wallet/domain/payment_gateway.dart';

final StateProvider<PaymentMethod> selectedPaymentProvider =
    StateProvider<PaymentMethod>((ref) => PaymentMethod.cash);

/// Payment preferences + the cash-wallet number that receives rewards, refunds
/// and withdrawals (Vodafone Cash / Etisalat Cash).
class PaymentMethodsScreen extends ConsumerStatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  ConsumerState<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends ConsumerState<PaymentMethodsScreen> {
  String _numberText = '';
  bool _prefilled = false;
  CashProvider _provider = CashProvider.vodafoneCash;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final bool captain = GoRouterState.of(context).uri.queryParameters['captain'] == '1' ||
            (ref.read(currentUserProvider)?.isCaptain ?? false);
        final PayoutDetails? payout =
            await ref.read(payoutDetailsForProvider(captain).future);
        if (payout == null || !mounted) return;
        setState(() {
          _provider = payout.provider;
          _numberText = payout.number;
          _prefilled = true;
        });
      } catch (_) {
        // The user can type the number manually.
      }
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _savePayout() async {
    setState(() => _saving = true);
    try {
      final bool captain = GoRouterState.of(context).uri.queryParameters['captain'] == '1' ||
          (ref.read(currentUserProvider)?.isCaptain ?? false);
      await ref.read(walletRepositoryFamilyProvider(captain)).savePayoutDetails(
            PayoutDetails(provider: _provider, number: _numberText.trim()),
          );
      ref.invalidate(payoutDetailsForProvider(captain));
      ref.invalidate(payoutDetailsProvider);
      if (mounted) showAppSnack(context, 'تم حفظ رقم محفظة المكافآت');
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PaymentMethod selected = ref.watch(selectedPaymentProvider);
    final PaymentGateway gateway = ref.watch(paymentGatewayProvider);
    // Card is offered only when the build allows it *and* the gateway can take
    // it. Paymob is postponed until the company exists, so today this is off and
    // the row says why instead of pretending.
    final bool cardOff =
        !FeatureFlags.cardPaymentsEnabled || !gateway.isAvailable;
    final bool captain = GoRouterState.of(context).uri.queryParameters['captain'] == '1' ||
        (ref.watch(currentUserProvider)?.isCaptain ?? false);
    final PayoutDetails? payout = ref.watch(payoutDetailsForProvider(captain)).valueOrNull;
    if (!_prefilled && payout != null) {
      _prefilled = true;
      _numberText = payout.number;
      _provider = payout.provider;
    }
    final AsyncValue<PaymentSettings> settingsAsync =
        ref.watch(paymentSettingsForProvider(captain));
    final PaymentSettings? settings = settingsAsync.valueOrNull;
    final Object? settingsError = settingsAsync.error;
    // The admin decides which payment methods exist. A failed read is not "no
    // methods" and must not be shown as one: `const PaymentSettings()` used to
    // stand in with the built-in three, so a switched-off method was offered as
    // available. The wallet number already saved for rewards stays visible so
    // the user keeps seeing where money goes.
    final List<CashProvider> providers = <CashProvider>{
      ...?settings?.activeProviders,
      if (payout != null) payout.provider,
    }.toList(growable: false);
    if (providers.isNotEmpty && !providers.contains(_provider)) {
      _provider = providers.first;
    }

    return Scaffold(
      appBar: const AppPageBar(title: 'طرق الدفع'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
        children: <Widget>[
          const SectionHeader(
            title: 'محفظة استلام المكافآت',
            subtitle: 'رقم فودافون كاش أو اتصالات كاش أو حساب إنستا باي الخاص بك',
          ),
          AppCard(
            color: AppColors.primarySoft,
            borderColor: AppColors.primary.withValues(alpha: 0.25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'نستخدم هذا الرقم لتحويل المكافآت والاسترداد ومبالغ السحب المعتمدة. تأكد أنه مفعّل ويستقبل التحويلات.',
                  style: theme.textTheme.bodySmall,
                ),
                AppSpacing.h12,
                if (settingsError != null)
                  Row(
                    children: <Widget>[
                      Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.danger),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          AppErrors.message(settingsError),
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref.invalidate(paymentSettingsForProvider(captain)),
                        child: Text(context.l10n.t('retry')),
                      ),
                    ],
                  )
                else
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
                TextFormField(
                  key: ValueKey<String>('payout-number-${payout?.number ?? ''}'),
                  initialValue: _numberText,
                  onChanged: (String value) => _numberText = value,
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
                    prefixIcon: const Icon(Icons.phone_android_rounded),
                    hintText: _provider.hint,
                  ),
                ),
                AppSpacing.h12,
                AppButton(
                  label: payout == null ? 'حفظ رقم المحفظة' : 'تحديث رقم المحفظة',
                  icon: Icons.save_rounded,
                  loading: _saving,
                  onPressed: _savePayout,
                ),
              ],
            ),
          ),
          AppSpacing.h16,
          const SectionHeader(title: 'طريقة دفع الرحلات', subtitle: 'تُختار عند تأكيد كل طلب'),
          ...PaymentMethod.values.map(
            (PaymentMethod method) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppCard(
                onTap: method == PaymentMethod.card && cardOff
                    ? null
                    : () => ref.read(selectedPaymentProvider.notifier).state = method,
                color: selected == method ? AppColors.primarySoft : null,
                borderColor: selected == method ? AppColors.primary : null,
                child: Row(
                  children: <Widget>[
                    Icon(
                      switch (method) {
                        PaymentMethod.cash => Icons.payments_rounded,
                        PaymentMethod.wallet => Icons.account_balance_wallet_rounded,
                        PaymentMethod.card => Icons.credit_card_rounded,
                      },
                      color: AppColors.primaryDark,
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(method.label, style: theme.textTheme.titleSmall),
                          Text(
                            method == PaymentMethod.wallet
                                ? 'يُخصم سعر الرحلة من الرصيد الذي تشحنه عبر فودافون/اتصالات كاش أو إنستا باي'
                                : method.description,
                            style: theme.textTheme.labelSmall,
                          ),
                          if (method == PaymentMethod.card && cardOff)
                            Text(
                              context.l10n.t('payment_card_unavailable'),
                              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.warning),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      selected == method
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected == method ? AppColors.primary : theme.colorScheme.outline,
                    ),
                  ],
                ),
              ),
            ),
          ),
          AppSpacing.h8,
          Text(
            'الشحن يتم بتحويل يدوي إلى رقم المنصة من شاشة المحفظة مع صورة الإيصال، ويعتمده الأدمن قبل إضافة الرصيد. لا تُخزَّن بيانات بطاقات داخل التطبيق.',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}
