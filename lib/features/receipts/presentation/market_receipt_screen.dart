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
import '../../market/domain/entities/market_models.dart';

/// The customer's receipt for a «محلك» order.
///
/// Same arrangement as the grocery and trip receipts: the reference and the
/// time, each item with its quantity and line total, then the split the order
/// actually records — subtotal, delivery, a promo as a minus line — then how it
/// was paid, then the total.
///
/// A market order carries its own money (`market_orders.subtotal`,
/// `delivery_fee`, `discount_amount`, `total`) and its own item rows with the
/// name and the unit price frozen at purchase, so nothing here is recomputed and
/// nothing is invented.
class MarketReceiptScreen extends StatelessWidget {
  const MarketReceiptScreen({super.key, required this.order});

  final MarketOrder order;

  static const String screenKey = 'market-receipt-screen';

  String _paymentWords(BuildContext context) => switch (order.status) {
        // The market order does not store a payment method: it is charged
        // through the delivery, so the receipt says how it is settled rather
        // than naming a method it does not know.
        _ => context.l10n.t('marketReceiptSettledOnDelivery'),
      };

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Scaffold(
      key: const ValueKey<String>(MarketReceiptScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.t('marketReceiptTitle'))),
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
                        // The readable number when the row has one. An id is
                        // not an order number and is never printed as one.
                        order.reference != null && order.reference!.trim().isNotEmpty
                            ? '${l10n.t('groceryReceiptOrder')} ${order.reference!.trim()}'
                            : l10n.t('marketReceiptTitle'),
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
                    key: const ValueKey<String>('market-receipt-date'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
                AppSpacing.h16,
                for (final MarketOrderItem item in order.items)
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
                          Numbers.money(item.unitPrice * item.qty),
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
            semanticKey: 'market-receipt-money',
            lines: <ReceiptLine>[
              ReceiptLine(l10n.t('receiptSubtotal'), Numbers.money(order.subtotal)),
              if (order.deliveryFee > 0)
                ReceiptLine(l10n.t('groceryReceiptDelivery'), Numbers.money(order.deliveryFee)),
              if (order.discountAmount > 0)
                ReceiptLine(
                  l10n.t('receiptSumDiscount'),
                  '- ${Numbers.money(order.discountAmount)}',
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
