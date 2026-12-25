import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/entities/kitchen_cart.dart';
import '../../domain/entities/kitchen_models.dart';
import 'kitchen_widgets.dart' show kitchenMoney;

/// The order as a receipt: a table a customer can read down, then the money,
/// then how it was paid.
///
/// The unit and the price in each row are the ones frozen onto the order when it
/// was placed — the dish's own unit is rewritten server-side inside
/// `place_kitchen_order`, so a cook renaming or repricing a dish tomorrow cannot
/// change a receipt printed today.
class KitchenReceiptTable extends StatelessWidget {
  const KitchenReceiptTable({super.key, required this.rows});

  /// `name`, not `displayName`: the unit has its own column here, and
  /// `displayName` appends «— كيلو» to the name, which would print the unit
  /// twice on one row.
  factory KitchenReceiptTable.fromCart(List<KitchenCartLine> lines) =>
      KitchenReceiptTable(
        rows: <KitchenReceiptRow>[
          for (final KitchenCartLine line in lines)
            KitchenReceiptRow(
              name: line.dish.name,
              unit: line.dish.unit,
              unitPrice: line.dish.price,
              qty: line.qty,
            ),
        ],
      );

  factory KitchenReceiptTable.fromOrder(List<KitchenOrderItem> items) =>
      KitchenReceiptTable(
        rows: <KitchenReceiptRow>[
          for (final KitchenOrderItem item in items)
            KitchenReceiptRow(
              name: item.name,
              unit: item.unit,
              unitPrice: item.unitPrice,
              qty: item.qty,
            ),
        ],
      );

  /// One row per line: name, unit, unit price, quantity, line total.
  final List<KitchenReceiptRow> rows;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      key: const ValueKey<String>('kitchen-receipt-table'),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: theme.dividerColor),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s8,
      ),
      child: Table(
        columnWidths: const <int, TableColumnWidth>{
          0: FlexColumnWidth(3.4),
          1: FlexColumnWidth(1.5),
          2: FlexColumnWidth(2.2),
          3: FlexColumnWidth(1),
          4: FlexColumnWidth(2.2),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: <TableRow>[
          TableRow(
            children: <Widget>[
              _head(context, 'kitchenReceiptItem'),
              _head(context, 'kitchenReceiptUnit'),
              // The currency lives in the header, not in every cell: «240.00
              // ج.م» wraps to two lines in a five-column table at 390 and a
              // receipt whose numbers wrap is a receipt nobody can read down.
              _head(context, 'kitchenReceiptPriceEgp'),
              _head(context, 'kitchenReceiptQty'),
              _head(context, 'kitchenReceiptLineTotalEgp', end: true),
            ],
          ),
          for (final KitchenReceiptRow row in rows)
            TableRow(
              children: <Widget>[
                _cell(row.name, bold: true),
                _cell(row.unit, muted: true),
                _cell(Numbers.number(row.unitPrice, decimals: 2), muted: true),
                _cell('${row.qty}'),
                _cell(Numbers.number(row.total, decimals: 2), bold: true, end: true),
              ],
            ),
        ],
      ),
    );
  }

  Widget _head(BuildContext context, String key, {bool end = false}) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s8),
        child: Text(
          context.l10n.t(key),
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
      );

  Widget _cell(String text, {bool bold = false, bool muted = false, bool end = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s6),
        child: Text(
          text,
          textAlign: end ? TextAlign.end : TextAlign.start,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: bold
              ? AppTextStyles.body13()
              : AppTextStyles.caption11(
                  muted ? AppColors.textSecondary : AppColors.textPrimary,
                ),
        ),
      );
}

/// One line of the receipt.
class KitchenReceiptRow {
  const KitchenReceiptRow({
    required this.name,
    required this.unit,
    required this.unitPrice,
    required this.qty,
  });

  final String name;
  final String unit;
  final double unitPrice;
  final int qty;

  double get total => unitPrice * qty;
}

/// How the order was paid: what was paid, what is left, and by which method.
///
/// [paid] and [due] are null on a database that does not carry the partial
/// payment columns yet; the block then shows the method alone rather than
/// inventing a paid amount.
class KitchenPaymentBlock extends StatelessWidget {
  const KitchenPaymentBlock({
    super.key,
    required this.method,
    this.paid,
    this.due,
  });

  final String method;
  final double? paid;
  final double? due;

  @override
  Widget build(BuildContext context) {
    final bool showAmounts = paid != null && due != null;
    return Container(
      key: const ValueKey<String>('kitchen-receipt-payment'),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Column(
        children: <Widget>[
          _line(context, 'kitchenReceiptMethod', _methodLabel(context)),
          if (showAmounts) ...<Widget>[
            _line(context, 'kitchenReceiptPaid', kitchenMoney(paid!)),
            _line(
              context,
              'kitchenReceiptDue',
              kitchenMoney(due!),
              highlight: due! > 0,
            ),
          ],
        ],
      ),
    );
  }

  String _methodLabel(BuildContext context) => switch (method) {
        'wallet' => context.l10n.t('kitchenPaymentWallet'),
        'visa' => context.l10n.t('kitchenPaymentVisa'),
        'instapay' => context.l10n.t('kitchenPaymentInstapay'),
        _ => context.l10n.t('kitchenPaymentCash'),
      };

  Widget _line(BuildContext context, String labelKey, String value,
          {bool highlight = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
        child: Row(
          children: <Widget>[
            Text(context.l10n.t(labelKey),
                style: AppTextStyles.caption11(AppColors.textSecondary)),
            const Spacer(),
            Text(
              value,
              style: highlight
                  ? AppTextStyles.h4(AppColors.danger)
                  : AppTextStyles.body13(),
            ),
          ],
        ),
      );
}
