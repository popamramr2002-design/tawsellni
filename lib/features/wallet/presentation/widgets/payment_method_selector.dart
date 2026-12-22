import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/feature_flags.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../data/payment_settings_repository.dart';
import '../../domain/payment_gateway.dart';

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
    PaymentMethodOption('cash', 'كاش', Icons.payments_rounded),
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
    PaymentMethodOption(
        'wallet', 'محفظة توصّلني', Icons.account_balance_wallet_rounded),
    PaymentMethodOption('valu', 'فاليو', Icons.schedule_rounded),
    PaymentMethodOption('points', 'نقاط المكافآت', Icons.stars_rounded),
  ];

  static bool isCardCode(String code) => PaymentMethodX.cardCodes.contains(code);

  static List<PaymentMethodOption> visible() {
    if (FeatureFlags.cardPaymentsEnabled) return all;
    return <PaymentMethodOption>[
      for (final PaymentMethodOption option in all)
        if (!isCardCode(option.code)) option,
    ];
  }

  static PaymentMethodOption? forCode(String code) {
    for (final PaymentMethodOption option in all) {
      if (option.code == code) return option;
    }
    return null;
  }
}

/// Which methods the admin has enabled. Read through the Step 4 repository,
/// which prefers the `payment_*` columns and falls back to the legacy JSONB row.
///
/// The repository behind it answers from a five-minute cache, so a rebuild or a
/// second booking form does not re-read the settings row.
final FutureProvider<PaymentMethodsSnapshot> paymentMethodsProvider =
    FutureProvider<PaymentMethodsSnapshot>(
  (ref) => ref.watch(paymentSettingsRepositoryProvider).load(),
);

/// One compact combo field for the payment methods.
///
/// It used to be a `Wrap` of up to fifteen `ChoiceChip`s, which buried the rest
/// of the booking screen under two or three rows of badges. Now the screen shows
/// a single field («طريقة الدفع: كاش») and the methods appear in a picker sheet:
/// every method is still reachable — the sheet lists all of them — but the form
/// keeps one row whether the dashboard enabled four methods or fifteen.
class PaymentMethodSelector extends ConsumerWidget {
  const PaymentMethodSelector({
    super.key,
    this.selected,
    this.onSelected,
  });

  final String? selected;
  final ValueChanged<String>? onSelected;

  static const String widgetKey = 'payment-method-selector';

  /// The field the rider taps to open the method picker.
  static const String fieldKey = 'payment-method-field';

  /// The only two methods that need no dashboard row to work: cash and the
  /// in-app wallet. Used when the settings request fails, so a rider can still
  /// finish a booking offline. An admin who enables nothing is a different
  /// case: the form then says so instead of inventing methods.
  static const List<String> fallbackCodes = <String>[
    'cash',
    'wallet',
  ];

  static List<PaymentMethodOption> _fallbackOptions() => <PaymentMethodOption>[
        for (final String code in fallbackCodes)
          if (PaymentMethodCatalog.forCode(code)
              case final PaymentMethodOption option)
            option,
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!FeatureFlags.paymentSelectorEnabled) return const SizedBox.shrink();

    final AsyncValue<PaymentMethodsSnapshot> async =
        ref.watch(paymentMethodsProvider);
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
            // A failed request must not remove the methods: fall back to the
            // ones that work without a settings row, with a short note.
            error: (Object error, _) => _field(context, _fallbackOptions()),
            data: (PaymentMethodsSnapshot snapshot) {
              final List<PaymentMethodOption> enabled = <PaymentMethodOption>[
                for (final PaymentMethodOption option
                    in PaymentMethodCatalog.visible())
                  if (snapshot.isEnabled(option.code)) option,
              ];
              // Nothing enabled is an admin decision, not a network failure:
              // never invent a method the platform is not accepting.
              if (enabled.isEmpty) {
                // The admin may have enabled only card methods, which this
                // build switches off. Say that in one line instead of «لا توجد
                // طرق دفع», which reads like a mistake.
                final bool cardOnly = PaymentMethodCatalog.all.any(
                  (PaymentMethodOption option) =>
                      snapshot.isEnabled(option.code) &&
                      PaymentMethodCatalog.isCardCode(option.code),
                );
                return Text(
                  context.l10n.t(
                    cardOnly ? 'payment_card_unavailable' : 'payment_no_methods',
                  ),
                  key: const ValueKey<String>('payment-methods-empty'),
                  style: AppTextStyles.body13(
                    cardOnly ? AppColors.textSecondary : AppColors.danger,
                  ),
                );
              }
              return _field(context, enabled);
            },
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, List<PaymentMethodOption> options) {
    // Only a method that is actually on offer can be the field's value. A card
    // code remembered from an earlier build (or saved before the flag was
    // switched off) must not show as a choice the rider can no longer make.
    PaymentMethodOption? chosen;
    for (final PaymentMethodOption option in options) {
      if (option.code == selected) {
        chosen = option;
        break;
      }
    }
    final bool empty = chosen == null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey<String>(fieldKey),
        borderRadius: AppRadius.mdAll,
        onTap: onSelected == null ? null : () => _openPicker(context, options),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                chosen?.icon ?? Icons.payments_outlined,
                size: 20,
                color: empty ? AppColors.textSecondary : AppColors.primary,
              ),
              AppSpacing.w12,
              Expanded(
                child: Text(
                  empty ? 'اختر طريقة الدفع' : chosen.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13(
                    empty ? AppColors.textSecondary : AppColors.textPrimary,
                  ),
                ),
              ),
              if (!empty)
                Text(
                  'تغيير',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              Icon(Icons.expand_more_rounded,
                  size: 20, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPicker(
      BuildContext context, List<PaymentMethodOption> options) async {
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheet) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: AppSpacing.s12),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s20, 0, AppSpacing.s20, AppSpacing.s8),
                child: Text('اختر طريقة الدفع',
                    style: AppTextStyles.h3(AppColors.textPrimary)),
              ),
              for (final PaymentMethodOption option in options)
                ListTile(
                  key: ValueKey<String>('payment-method-${option.code}'),
                  leading: Icon(option.icon, color: AppColors.primary),
                  title: Text(option.label,
                      style: AppTextStyles.body13(AppColors.textPrimary)),
                  trailing: selected == option.code
                      ? const Icon(Icons.check_rounded,
                          color: AppColors.success)
                      : null,
                  onTap: () => Navigator.of(sheet).pop(option.code),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onSelected?.call(picked);
  }
}
