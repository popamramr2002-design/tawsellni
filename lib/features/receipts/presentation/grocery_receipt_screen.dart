import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/receipt/receipt_qr.dart';
import '../../../core/receipts/receipt_block.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../grocery/domain/entities/grocery_order_model.dart';

/// The customer's receipt for a «محلك» order.
///
/// The owner's spec: the order reference, the date and time, the store, each
/// item as its own line with its quantity and line total, then the money, then
/// how it was paid.
///
/// One honest limit, and it is in the data rather than the design: a grocery
/// order records one total, not a subtotal and a delivery fee. So the receipt
/// prints the items and then the total it was actually charged, and does not
/// split a number the order never split. A receipt that invents a delivery fee
/// to look complete is worse than one that shows the total.
class GroceryReceiptScreen extends StatelessWidget {
  const GroceryReceiptScreen({super.key, required this.order});

  final GroceryOrder order;

  static const String screenKey = 'grocery-receipt-screen';

  String _paymentWords(BuildContext context) => switch (order.paymentMethod) {
        'wallet' => context.l10n.t('kitchenPaymentWallet'),
        'visa' => context.l10n.t('kitchenPaymentVisa'),
        'instapay' => context.l10n.t('kitchenPaymentInstapay'),
        _ => context.l10n.t('kitchenPaymentCash'),
      };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Scaffold(
      key: const ValueKey<String>(GroceryReceiptScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.t('groceryReceiptTitle'))),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${l10n.t('groceryReceiptOrder')} '
                        '${orderRef(order.id, order.reference)}',
                        style: AppTextStyles.h2(AppColors.textPrimary),
                      ),
                    ),
                    ReceiptQr(data: order.id, size: 56),
                  ],
                ),
                if (order.createdAt != null) ...<Widget>[
                  AppSpacing.h4,
                  Text(
                    Dates.dayTime(order.createdAt!),
                    key: const ValueKey<String>('grocery-receipt-date'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
                AppSpacing.h16,
                // Each item as its own line: the name, the quantity, and what
                // that line cost — the three things a customer checks.
                for (final GroceryOrderItem item in order.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${item.name} × ${Numbers.count(item.qty)}',
                            style: AppTextStyles.body13(AppColors.textPrimary),
                          ),
                        ),
                        Text(
                          Numbers.money(item.total),
                          style: AppTextStyles.body13(AppColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          AppSpacing.h12,
          ReceiptBlock(
            semanticKey: 'grocery-receipt-money',
            lines: <ReceiptLine>[
              // The split the order records: what the goods cost, what the
              // delivery and the service added, and what a coupon took off —
              // each only when the order actually carries it.
              if (order.subtotal > 0)
                ReceiptLine(l10n.t('receiptSubtotal'), Numbers.money(order.subtotal)),
              if (order.deliveryFee > 0)
                ReceiptLine(l10n.t('groceryReceiptDelivery'), Numbers.money(order.deliveryFee)),
              if (order.serviceFee > 0)
                ReceiptLine(l10n.t('groceryReceiptService'), Numbers.money(order.serviceFee)),
              if (order.discount > 0)
                ReceiptLine(
                  l10n.t('receiptSumDiscount'),
                  '- ${Numbers.money(order.discount)}',
                  kind: ReceiptLineKind.paid,
                ),
              ReceiptLine(l10n.t('tripReceiptPayment'), _paymentWords(context)),
              ReceiptLine(
                l10n.t('tripReceiptPaid'),
                Numbers.money(order.total),
                kind: ReceiptLineKind.total,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
