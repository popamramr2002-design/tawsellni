import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../domain/entities/kitchen_models.dart';
import 'kitchen_widgets.dart';

/// Her order lines, as a table, on both screens that show them.
///
/// It exists because the two screens had drifted: the detail sheet drew a real
/// table — header row, fixed column widths, figures on the same baseline as the
/// dish — and the card in her list drew a loose row where every number landed
/// wherever its own length put it. Two rows of the same order did not line up,
/// so the one thing a list of numbers is for, comparing them, did not work.
///
/// **Dense is three columns, not four.** The card has 256 points at 320 wide
/// once the list padding and the card padding are taken; four columns leave
/// fifty for the dish name, which is not a name, it is a stump. The unit price
/// stays on the sheet, one tap away, where there is room for it. The line total
/// — what that dish is worth to her — is on both.
class KitchenOrderLines extends StatelessWidget {
  const KitchenOrderLines({
    super.key,
    required this.items,
    this.dense = false,
    this.prefix = 'cook-order',
  });

  final List<KitchenOrderItem> items;
  final bool dense;

  /// Keys are prefixed per screen so both tables can be found and asserted on
  /// without one shadowing the other. The default reproduces the keys the
  /// detail sheet has always had: `cook-order-column-item`,
  /// `cook-order-line-<dish>`.
  final String prefix;

  static const double _qtyWidth = 40;
  static const double _priceWidth = 78;
  static const double _totalWidth = 88;
  static const double _denseQtyWidth = 32;
  static const double _denseTotalWidth = 84;

  double get _qty => dense ? _denseQtyWidth : _qtyWidth;
  double get _total => dense ? _denseTotalWidth : _totalWidth;

  @override
  Widget build(BuildContext context) {
    final TextStyle head = AppTextStyles.caption11Strong();
    final TextStyle name = AppTextStyles.body13();
    final TextStyle figure = dense
        ? AppTextStyles.caption11(AppColors.textPrimary)
        : AppTextStyles.body13(AppColors.textPrimary);
    final TextStyle strongFigure = dense
        ? AppTextStyles.caption11Strong(AppColors.textPrimary)
        : AppTextStyles.body13Strong(AppColors.textPrimary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // The header names the columns once, on the sheet. On the card it would
        // repeat above every order in the list, which is clutter, not a table:
        // there the fixed widths and the shared baseline do the aligning.
        if (!dense) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  context.l10n.t('cookOrderColumnItem'),
                  key: ValueKey<String>('$prefix-column-item'),
                  style: head,
                ),
              ),
              SizedBox(
                width: _qty,
                child: Text(
                  context.l10n.t('cookOrderColumnQty'),
                  key: ValueKey<String>('$prefix-column-qty'),
                  textAlign: TextAlign.center,
                  style: head,
                ),
              ),
              SizedBox(
                width: _priceWidth,
                child: Text(
                  context.l10n.t('cookOrderColumnPrice'),
                  key: ValueKey<String>('$prefix-column-price'),
                  textAlign: TextAlign.end,
                  style: head,
                ),
              ),
              SizedBox(
                width: _total,
                child: Text(
                  context.l10n.t('cookOrderColumnTotal'),
                  key: ValueKey<String>('$prefix-column-total'),
                  textAlign: TextAlign.end,
                  style: head,
                ),
              ),
            ],
          ),
          const Divider(height: AppSpacing.s16),
        ],
        for (final KitchenOrderItem item in items) ...<Widget>[
          Row(
            key: ValueKey<String>('$prefix-line-${item.dishId}'),
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Text(
                  // The size rides with the name when she chose one, and the unit
                  // only when she did not: a size already says how the dish is
                  // sold, and printing «ملوخية · طبق · طبق» is the duplication
                  // that put the dish's unit under a size's name.
                  // Empty unit on rows written before the freeze (20270211), so
                  // those lines print exactly as they always did.
                  item.sizeName != null && item.sizeName!.isNotEmpty
                      ? '${item.name} — ${item.sizeName}'
                      : (item.unit.isEmpty ? item.name : '${item.name} · ${item.unit}'),
                  maxLines: dense ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: name,
                ),
              ),
              SizedBox(
                width: _qty,
                child: Text(
                  '${item.qty}',
                  textAlign: TextAlign.center,
                  style: figure,
                ),
              ),
              if (!dense)
                SizedBox(
                  width: _priceWidth,
                  child: Text(
                    // No forced LTR: the currency is Arabic and belongs on the
                    // side the rest of the app puts it, or one column reads
                    // backwards against every other number on the screen.
                    kitchenMoney(item.unitPrice),
                    key: ValueKey<String>('$prefix-line-price-${item.dishId}'),
                    textAlign: TextAlign.end,
                    style: figure,
                  ),
                ),
              SizedBox(
                width: _total,
                child: Text(
                  kitchenMoney(item.total),
                  key: ValueKey<String>('$prefix-line-total-${item.dishId}'),
                  textAlign: TextAlign.end,
                  style: strongFigure,
                ),
              ),
            ],
          ),
          // The extras, each with the price it was charged at, under the dish they
          // belong to. They are charged once per line, so this is the whole of
          // what they add.
          if (item.addons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s2, bottom: AppSpacing.s2),
              child: Text(
                <String>[
                  for (final KitchenOrderAddon addon in item.addons)
                    '+ ${addon.name} ${kitchenMoney(addon.price)}',
                ].join('  '),
                key: ValueKey<String>('$prefix-line-addons-${item.dishId}'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ),
          if (!dense || item != items.last) Divider(height: dense ? AppSpacing.s8 : AppSpacing.s12),
        ],
      ],
    );
  }
}
