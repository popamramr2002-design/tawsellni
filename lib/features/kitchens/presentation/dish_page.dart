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
/// Sizes and extras live here (20270215): a size is a chip that changes the
/// price and the unit on the line, an extra is a tick that adds its own price
/// once. Both are priced again by the database when the order is placed, so this
/// screen is a chooser, not a price list.
///
/// One thing it deliberately does not have: **a special-instructions box.** The
/// kitchen cart has no per-line note and the order payload has no field for one,
/// so a box here would collect a sentence and drop it. It goes in when the note
/// has somewhere to live.
class DishPage extends ConsumerStatefulWidget {
  const DishPage({
    super.key,
    required this.kitchen,
    required this.dish,
    required this.onAdd,
    this.extras = DishExtras.none,
  });

  final Kitchen kitchen;
  final KitchenDish dish;

  /// The sizes and the extras of this dish. Empty means a dish sold one way at
  /// one price, which is how every dish behaved before 20270215.
  final DishExtras extras;

  /// Called with the quantity and the choices she made. The caller owns the cart.
  final void Function(int qty, DishSize? size, List<DishAddon> addons) onAdd;

  @override
  ConsumerState<DishPage> createState() => _DishPageState();
}

class _DishPageState extends ConsumerState<DishPage> {
  int _qty = 1;
  DishSize? _size;
  final Set<String> _addonIds = <String>{};

  @override
  void initState() {
    super.initState();
    // The first size is the default, so the price on the bar is a real price
    // rather than the dish's price with a size chosen silently underneath it.
    if (widget.extras.sizes.isNotEmpty) {
      _size = widget.extras.sizes.firstWhere(
        (DishSize s) => s.available,
        orElse: () => widget.extras.sizes.first,
      );
    }
  }

  List<DishAddon> get _chosenAddons => <DishAddon>[
        for (final DishAddon a in widget.extras.addons)
          if (_addonIds.contains(a.id)) a,
      ];

  double get _unitPrice => _size?.price ?? widget.dish.price;

  double get _addonsTotal =>
      _chosenAddons.fold<double>(0, (double sum, DishAddon a) => sum + a.price);

  bool get _buyable => widget.dish.available;

  @override
  Widget build(BuildContext context) {
    final KitchenDish dish = widget.dish;
    final double total = (_unitPrice * _qty) + _addonsTotal;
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
                // With no photo there is no band at all — a full-width empty
                // block with a cutlery mark in the middle is a fifth of the
                // sheet showing nothing, and the name should start higher
                // instead. (The same complaint took the placeholder off the
                // kitchen card.)
                if ((dish.photoUrl ?? '').trim().isNotEmpty)
                  KitchenImage(
                    url: dish.photoUrl,
                    height: 208,
                    radius: 0,
                    icon: Icons.rice_bowl_rounded,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s16,
                    AppSpacing.s16,
                    AppSpacing.s8,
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
                          Text(
                            kitchenMoney(dish.price),
                            key: const ValueKey<String>('dish-page-price'),
                            style: AppTextStyles.h3(AppColors.primary),
                          ),
                        ],
                      ),
                      if ((dish.description ?? '').trim().isNotEmpty) ...<Widget>[
                        AppSpacing.h8,
                        Text(
                          dish.description!,
                          style: AppTextStyles.body13(AppColors.textBody),
                        ),
                      ],
                      if (widget.extras.sizes.isNotEmpty) ...<Widget>[
                        AppSpacing.h16,
                        Text(
                          context.l10n.t('dishSizeLabel'),
                          style: AppTextStyles.body13Strong(),
                        ),
                        AppSpacing.h8,
                        Wrap(
                          spacing: AppSpacing.s8,
                          runSpacing: AppSpacing.s8,
                          children: <Widget>[
                            for (final DishSize size in widget.extras.sizes)
                              _choiceChip(
                                key: ValueKey<String>('dish-size-${size.id}'),
                                label: '${size.name} · ${kitchenMoney(size.price)}',
                                selected: _size?.id == size.id,
                                enabled: size.available,
                                onTap: () => setState(() => _size = size),
                              ),
                          ],
                        ),
                      ],
                      if (widget.extras.addons.isNotEmpty) ...<Widget>[
                        AppSpacing.h16,
                        Text(
                          context.l10n.t('dishAddonsLabel'),
                          style: AppTextStyles.body13Strong(),
                        ),
                        AppSpacing.h8,
                        Wrap(
                          spacing: AppSpacing.s8,
                          runSpacing: AppSpacing.s8,
                          children: <Widget>[
                            for (final DishAddon addon in widget.extras.addons)
                              _choiceChip(
                                key: ValueKey<String>('dish-addon-${addon.id}'),
                                label: '${addon.name} · ${kitchenMoney(addon.price)}',
                                selected: _addonIds.contains(addon.id),
                                enabled: addon.available,
                                onTap: () => setState(() {
                                  if (!_addonIds.remove(addon.id)) _addonIds.add(addon.id);
                                }),
                              ),
                          ],
                        ),
                      ],
                      AppSpacing.h12,
                      Row(
                        children: <Widget>[
                          // Her kitchen's name, so a dish opened from a link is
                          // never food from nowhere.
                          Icon(Icons.storefront_rounded, size: 16, color: AppColors.textSecondary),
                          AppSpacing.w8,
                          Expanded(
                            child: Text(
                              widget.kitchen.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                      if (!_buyable) ...<Widget>[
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
              ],
            ),
          ),
        ),
        _bar(context, total),
      ],
    );
  }

  /// The sticky bottom bar: the quantity on one end, the action with the running
  /// total on the other, so the price of what she is about to add is inside the
  /// thing she presses.
  /// One chip style for sizes and for extras: filled when chosen, outlined when
  /// not, and visibly disabled when the cook has run out. The filter sheet taught
  /// this the hard way — two selected styles in one screen read as two meanings.
  Widget _choiceChip({
    required Key key,
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        key: key,
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : AppColors.surface,
            borderRadius: AppRadius.pillAll,
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
          ),
          child: Text(
            label,
            style: AppTextStyles.caption11Strong(
              enabled
                  ? (selected ? AppColors.onPrimary : AppColors.textSecondary)
                  : AppColors.textSecondary,
            ),
          ),
        ),
      );

  Widget _bar(BuildContext context, double total) {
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
        child: _buyable
            ? Row(
                children: <Widget>[
                  QuantityStepper(
                    value: _qty,
                    onChanged: (int next) => setState(() => _qty = next),
                  ),
                  AppSpacing.w12,
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        key: const ValueKey<String>('dish-page-add'),
                        onPressed: () => widget.onAdd(_qty, _size, _chosenAddons),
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

/// Opens the dish page as a sheet over the kitchen that is already on screen.
Future<void> showDishPage(
  BuildContext context, {
  required Kitchen kitchen,
  required KitchenDish dish,
  required void Function(int qty, DishSize? size, List<DishAddon> addons) onAdd,
  DishExtras extras = DishExtras.none,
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
      child: DishPage(kitchen: kitchen, dish: dish, onAdd: onAdd, extras: extras),
    ),
  );
}
