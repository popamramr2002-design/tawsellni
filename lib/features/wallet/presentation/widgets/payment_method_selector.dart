import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/feature_flags.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../data/payment_settings_repository.dart';

/// One selectable payment method (code + Arabic label + icon).
@immutable
class PaymentMethodOption {
  const PaymentMethodOption(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;
}

/// The fifteen methods seeded by migration 0028, in display order.
class PaymentMethodCatalog {
  const PaymentMethodCatalog._();

  static const List<PaymentMethodOption> all = <PaymentMethodOption>[
    PaymentMethodOption('vodafone', 'فودافون كاش', Icons.phone_iphone_rounded),
    PaymentMethodOption('orange', 'أورنج كاش', Icons.phone_iphone_rounded),
    PaymentMethodOption('etisalat', 'اتصالات كاش', Icons.phone_iphone_rounded),
    PaymentMethodOption('we', 'وي كاش', Icons.phone_iphone_rounded),
    PaymentMethodOption('instapay', 'إنستا باي', Icons.bolt_rounded),
    PaymentMethodOption('fawry', 'فوري', Icons.storefront_rounded),
    PaymentMethodOption('visa', 'فيزا', Icons.credit_card_rounded),
    PaymentMethodOption('mastercard', 'ماستركارد', Icons.credit_card_rounded),
    PaymentMethodOption('meeza', 'ميزة', Icons.credit_card_rounded),
    PaymentMethodOption('apple', 'آبل باي', Icons.phone_android_rounded),
    PaymentMethodOption('google', 'جوجل باي', Icons.phone_android_rounded),
    PaymentMethodOption('cash', 'كاش', Icons.payments_rounded),
    PaymentMethodOption('wallet', 'محفظة توصّلني', Icons.account_balance_wallet_rounded),
    PaymentMethodOption('valu', 'فاليو', Icons.schedule_rounded),
    PaymentMethodOption('points', 'نقاط المكافآت', Icons.stars_rounded),
  ];

  static PaymentMethodOption? forCode(String code) {
    for (final PaymentMethodOption option in all) {
      if (option.code == code) return option;
    }
    return null;
  }
}

/// Which methods the admin has enabled. Read through the Step 4 repository,
/// which prefers the `payment_*` columns and falls back to the legacy JSONB row.
final FutureProvider<PaymentMethodsSnapshot> paymentMethodsProvider =
    FutureProvider<PaymentMethodsSnapshot>(
  (ref) => ref.watch(paymentSettingsRepositoryProvider).load(),
);

/// Horizontal picker for the enabled payment methods.
///
/// Behind `payment_selector_enabled` (default false) until the checkout screen
/// consumes it in Step 8. Renders nothing while the flag is off, so dropping it
/// into a screen now is safe.
class PaymentMethodSelector extends ConsumerWidget {
  const PaymentMethodSelector({
    super.key,
    this.selected,
    this.onSelected,
  });

  final String? selected;
  final ValueChanged<String>? onSelected;

  static const String widgetKey = 'payment-method-selector';

  /// The methods that need no dashboard row to work: cash, the in-app wallet and
  /// the two most used Egyptian wallets plus InstaPay. Used when the settings
  /// request fails or returns nothing enabled, so a rider is never left with no
  /// way to pay (and therefore no way to finish the booking).
  static const List<String> fallbackCodes = <String>[
    'cash',
    'wallet',
    'vodafone',
    'instapay',
    'visa',
  ];

  static List<PaymentMethodOption> _fallbackOptions() => <PaymentMethodOption>[
        for (final String code in fallbackCodes)
          if (PaymentMethodCatalog.forCode(code) case final PaymentMethodOption option) option,
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!FeatureFlags.paymentSelectorEnabled) return const SizedBox.shrink();

    final AsyncValue<PaymentMethodsSnapshot> async = ref.watch(paymentMethodsProvider);
    return Semantics(
      container: true,
      label: 'طرق الدفع المتاحة',
      child: Column(
        key: const ValueKey<String>(widgetKey),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('طريقة الدفع', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          async.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.s12),
              child: LinearProgressIndicator(minHeight: 3),
            ),
            // A failed request must not remove every chip: fall back to the
            // methods that work without a settings row, with a short note.
            error: (Object error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _chips(_fallbackOptions(), selected, onSelected),
                AppSpacing.h4,
                Text(
                  'تعذّر تحميل كل طرق الدفع — المتاح الآن ما يظهر بالأعلى.',
                  key: const ValueKey<String>('payment-methods-error'),
                  style: AppTextStyles.caption11(AppColors.danger),
                ),
              ],
            ),
            data: (PaymentMethodsSnapshot snapshot) {
              final List<PaymentMethodOption> enabled = <PaymentMethodOption>[
                for (final PaymentMethodOption option in PaymentMethodCatalog.all)
                  if (snapshot.isEnabled(option.code)) option,
              ];
              if (enabled.isEmpty) {
                return _chips(_fallbackOptions(), selected, onSelected);
              }
              return _chips(enabled, selected, onSelected);
            },
          ),
        ],
      ),
    );
  }

  Widget _chips(
    List<PaymentMethodOption> options,
    String? selected,
    ValueChanged<String>? onSelected,
  ) =>
      Wrap(
        spacing: AppSpacing.s8,
        runSpacing: AppSpacing.s8,
        children: <Widget>[
          for (final PaymentMethodOption option in options)
            ChoiceChip(
              key: ValueKey<String>('payment-method-${option.code}'),
              avatar: Icon(
                option.icon,
                size: 16,
                color: selected == option.code ? Colors.white : AppColors.primary,
              ),
              label: Text(option.label),
              selected: selected == option.code,
              onSelected: (_) => onSelected?.call(option.code),
            ),
        ],
      );
}
