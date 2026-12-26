import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/quantity_stepper.dart';
import '../domain/entities/kitchen_models.dart';
import 'widgets/kitchen_widgets.dart';

/// One dish, over her kitchen.
///
/// It is a sheet and not a screen: the customer is choosing food from a menu she
/// was just scrolling, and taking the menu away to show a description loses her
/// place. It is also a route (`/kitchens/k/:id/dish/:dishId`), which is what
/// makes a single dish something the cook can send on WhatsApp — the sheet is
/// how it feels, the URL is how it travels.
///
/// **Units.** A dish can be sold by the kilo, the half and the quarter, each at
/// its own price. Those are dish rows of their own (see `parent_id`), so this
/// sheet lists them and gives each one its own «أضف للسلة» — the unit changes
/// the price, the quantity changes the count, and the two never get confused. A
/// dish with no units draws exactly as it did before.
///
/// Two things it deliberately does not have, because the app cannot carry them
/// yet rather than because they were forgotten:
///   * **options and add-ons.** `kitchen_dishes` has no options table, so the
///     only choice a dish has is its unit.
///   * **a special-instructions box.** The kitchen cart has no per-line note and
///     the order payload has no field for one, so a box here would collect a
///     sentence and drop it. It goes in when the note has somewhere to live.
class DishPage extends ConsumerStatefulWidget {
  const DishPage({
    super.key,
    required this.kitchen,
    required this.dish,
    required this.onAdd,
    this.units = const <KitchenDish>[],
  });

  final Kitchen kitchen;

  /// The dish that was tapped. It is also the default unit — the one the control
  /// outside this sheet adds — so it always has a price of its own.
  final KitchenDish dish;

  /// Every unit of this dish, the head first. Empty or a single entry means the
  /// dish is sold one way only.
  final List<KitchenDish> units;

  /// Called with the unit chosen and the quantity. The caller owns the cart.
  final void Function(KitchenDish unit, int qty) onAdd;

  @override
  ConsumerState<DishPage> createState() => _DishPageState();
}

class _DishPageState extends ConsumerState<DishPage> {
  /// One quantity per unit, so choosing three kilos does not set the half-kilo
  /// row to three as well.
  final Map<String, int> _qty = <String, int>{};

  /// A cap that keeps a fat-fingered hold from ordering a tray. The cart itself
  /// has no limit; this only bounds one press of one control.
  static const int _maxPerAdd = 20;

  List<KitchenDish> get _units =>
      widget.units.isEmpty ? <KitchenDish>[widget.dish] : widget.units;

  int _qtyOf(String dishId) => _qty[dishId] ?? 1;

  @override
  Widget build(BuildContext context) {
    final KitchenDish dish = widget.dish;
    final bool many = _units.length > 1;
    final double total = dish.price * _qtyOf(dish.id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // The photo takes the top of the sheet and runs edge to edge: it
                // is the one thing a customer decides on before reading a word.
                // With no photo there is no band at all.
                if ((dish.photoUrl ?? '').trim().isNotEmpty)
                  KitchenImage(
                    url: dish.photoUrl,
                    height: 208,
                    radius: 0,
                    icon: Icons.rice_bowl_rounded,
                    fallbackLabel: dish.name,
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s16,
                    AppSpacing.s16,
                    many ? AppSpacing.s4 : AppSpacing.s8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              dish.name,
                              key: const ValueKey<String>('dish-page-name'),
                              style: AppTextStyles.h2(AppColors.textPrimary),
                            ),
                          ),
                          AppSpacing.w12,
                          // One price, or the lowest of several: a single number
                          // on a dish sold three ways would be a price the
                          // customer cannot actually pay for the whole dish.
                          Text(
                            many
                                ? context.l10n
                                    .t('kitchenFromPrice', <String, Object?>{
                                    'price': kitchenMoney(lowestPrice(_units)),
                                  })
                                : kitchenMoney(dish.price),
                            key: const ValueKey<String>('dish-page-price'),
                            style: AppTextStyles.h3(AppColors.primary),
                          ),
                        ],
                      ),
                      if ((dish.description ?? '')
                          .trim()
                          .isNotEmpty) ...<Widget>[
                        AppSpacing.h8,
                        Text(
                          dish.description!,
                          style: AppTextStyles.body13(AppColors.textBody),
                        ),
                      ],
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          // Her kitchen's name, so a dish opened from a link is
                          // never food from nowhere.
                          Icon(Icons.storefront_rounded,
                              size: 16, color: AppColors.textSecondary),
                          AppSpacing.w8,
                          Expanded(
                            child: Text(
                              widget.kitchen.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption11(
                                  AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                      if (!many && !dish.available) ...<Widget>[
                        AppSpacing.h12,
                        // A different sentence from «مش بنوصل لمنطقتك» on
                        // purpose: this one is temporary and hers.
                        Text(
                          context.l10n.t('kitchenUnavailable'),
                          key: const ValueKey<String>('dish-page-unavailable'),
                          style: AppTextStyles.body13(AppColors.danger),
                        ),
                      ],
                    ],
                  ),
                ),
                if (many)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.s16,
                      0,
                      AppSpacing.s16,
                      AppSpacing.s16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          context.l10n.t('kitchenUnitsTitle'),
                          style: AppTextStyles.h4(AppColors.textPrimary),
                        ),
                        AppSpacing.h8,
                        for (final KitchenDish unit in _units) ...<Widget>[
                          _UnitRow(
                            unit: unit,
                            qty: _qtyOf(unit.id),
                            onQty: (int next) =>
                                setState(() => _qty[unit.id] = next),
                            onAdd: () => widget.onAdd(unit, _qtyOf(unit.id)),
                          ),
                          AppSpacing.h8,
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        // The single-unit bar. With several units the add button lives on each
        // unit, because «أضف» has to say which one it is adding.
        if (!many) _bar(context, total),
      ],
    );
  }

  /// The sticky bottom bar: the quantity on one end, the action with the running
  /// total on the other, so the price of what she is about to add is inside the
  /// thing she presses.
  Widget _bar(BuildContext context, double total) {
    final KitchenDish dish = widget.dish;
    final bool buyable = dish.available;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s16,
          AppSpacing.s12,
          AppSpacing.s16,
          AppSpacing.s12,
        ),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: buyable
            ? Row(
                children: <Widget>[
                  QuantityStepper(
                    value: _qtyOf(dish.id),
                    max: _maxPerAdd,
                    onChanged: (int next) =>
                        setState(() => _qty[dish.id] = next),
                  ),
                  AppSpacing.w12,
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        key: const ValueKey<String>('dish-page-add'),
                        onPressed: () => widget.onAdd(dish, _qtyOf(dish.id)),
                        child: Text(
                          '${context.l10n.t('kitchenAddToCart')} ${kitchenMoney(total)}',
                          key: const ValueKey<String>('dish-page-add-label'),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Container(
                key: const ValueKey<String>('dish-page-unavailable-bar'),
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Text(
                  context.l10n.t('kitchenUnavailable'),
                  style: AppTextStyles.body13(AppColors.textSecondary),
                ),
              ),
      ),
    );
  }
}

/// One unit of a dish: what it is, what it costs, how many, and the button that
/// puts it in the cart. Its own button, because each unit is its own price.
class _UnitRow extends StatelessWidget {
  const _UnitRow({
    required this.unit,
    required this.qty,
    required this.onQty,
    required this.onAdd,
  });

  final KitchenDish unit;
  final int qty;
  final ValueChanged<int> onQty;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('dish-unit-${unit.id}'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  unit.unit.trim().isEmpty ? unit.name : unit.unit,
                  key: ValueKey<String>('dish-unit-name-${unit.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body13Strong(AppColors.textPrimary),
                ),
                AppSpacing.h2,
                Text(
                  unit.available
                      ? kitchenMoney(unit.price)
                      : context.l10n.t('kitchenUnavailable'),
                  key: ValueKey<String>('dish-unit-price-${unit.id}'),
                  style: AppTextStyles.body13Strong(
                    unit.available
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (unit.available) ...<Widget>[
            QuantityStepper(
              value: qty,
              compact: true,
              onChanged: onQty,
            ),
            AppSpacing.w8,
            // Bounded on purpose: a Row lays a non-flexible child out with an
            // unbounded width, and a Material button asked for infinite width
            // throws instead of shrinking to its label.
            SizedBox(
              height: 40,
              child: FilledButton(
                key: ValueKey<String>('dish-unit-add-${unit.id}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 40),
                  maximumSize: const Size(112, 40),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
                ),
                onPressed: onAdd,
                child: Text(context.l10n.t('kitchenAddToCart')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens the dish page as a sheet over the kitchen that is already on screen.
Future<void> showDishPage(
  BuildContext context, {
  required Kitchen kitchen,
  required KitchenDish dish,
  required void Function(KitchenDish unit, int qty) onAdd,
  List<KitchenDish> units = const <KitchenDish>[],
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.s20)),
    ),
    builder: (BuildContext inner) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(inner).height * 0.9,
      ),
      child: DishPage(kitchen: kitchen, dish: dish, onAdd: onAdd, units: units),
    ),
  );
}
