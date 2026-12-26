import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/dish_filter.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'kitchen_dish_actions.dart';
import 'widgets/kitchen_owner_entry.dart';
import '../../../core/widgets/buttons.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens` — the home-food entry: every kitchen the operator published.
///
/// This is the screen the «أكل» tile opens. It carries the two things a
/// customer needs before tapping anything: where the kitchens are (an area, not
/// an address) and how the cart is doing.
class KitchensHomeScreen extends ConsumerStatefulWidget {
  const KitchensHomeScreen({super.key});

  static const String screenKey = 'kitchens-home-screen';

  @override
  ConsumerState<KitchensHomeScreen> createState() => _KitchensHomeScreenState();
}

class _KitchensHomeScreenState extends ConsumerState<KitchensHomeScreen> {
  /// What the customer narrowed by: «القسم والوحدة والسعر والمطبخ», his four.
  DishFilter _filter = const DishFilter();

  /// The kitchen's name or area, typed.
  final TextEditingController _kitchenQuery = TextEditingController();

  /// The price ceiling, typed. Parsed on change; an empty box is no ceiling.
  final TextEditingController _maxPrice = TextEditingController();

  @override
  void dispose() {
    _kitchenQuery.dispose();
    _maxPrice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Kitchen>> async = ref.watch(kitchensProvider(null));
    final Map<String, List<KitchenDish>> previews =
        ref.watch(kitchenPreviewsProvider).valueOrNull ??
            const <String, List<KitchenDish>>{};
    final KitchenCart cart = ref.watch(kitchenCartProvider);

    return ServiceScaffold(
      serviceId: 'kitchens',
      title: context.l10n.t('kitchenListTitle'),
      screenKey: const ValueKey<String>(KitchensHomeScreen.screenKey),
      actions: const <Widget>[_KitchenCartButton()],
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s12,
              AppSpacing.s16,
              0,
            ),
            child: ServicePageNote(text: context.l10n.t('kitchenListNote')),
          ),
          Expanded(
            child: async.when(
              loading: () => const LoadingSkeleton(itemCount: 3, height: 220),
              error: (Object error, _) => ServicePageBody(
                onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                children: <Widget>[
                  ErrorState(
                    message: kitchenErrorText(
                      context,
                      kitchenReadErrorCode(error),
                    ),
                    onRetry: () => ref.invalidate(kitchensProvider(null)),
                  ),
                ],
              ),
              data: (List<Kitchen> allKitchens) {
                final List<Kitchen> kitchens = DishFilter.kitchensFor(
                  allKitchens,
                  previews,
                  _filter,
                  query: _kitchenQuery.text,
                );
                if (kitchens.isEmpty && allKitchens.isNotEmpty) {
                  // The operator has kitchens; this customer's filter has none.
                  // Saying «مفيش مطابخ» here would be a lie about the app.
                  return ServicePageBody(
                    onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                    children: <Widget>[
                      _filterBar(context, allKitchens),
                      AppSpacing.h16,
                      EmptyState(
                        title: context.l10n.t('kitchenFilterEmpty'),
                        message: context.l10n.t('kitchenFilterEmptyHint'),
                        icon: Icons.filter_alt_off_rounded,
                      ),
                    ],
                  );
                }
                if (kitchens.isEmpty) {
                  return ServicePageBody(
                    onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                    children: <Widget>[
                      EmptyState(
                        title: context.l10n.t('kitchenListEmpty'),
                        message: context.l10n.t('kitchenListEmptyHint'),
                        icon: Icons.restaurant_menu_rounded,
                        // The empty state used to promise «افتحي مطبخك» to
                        // everyone. The entry below it decides from her state.
                        actionLabel: null,
                      ),
                      AppSpacing.h8,
                      const KitchenOwnerEntry(),
                    ],
                  );
                }
                return ServicePageBody(
                  onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                  children: <Widget>[
                    _filterBar(context, allKitchens),
                    AppSpacing.h12,
                    for (final Kitchen kitchen in kitchens) ...<Widget>[
                      KitchenCard(
                        kitchen: kitchen,
                        // A unit row is never a dish of its own: the head is the
                        // tile, and its units are the choice behind it. Under a
                        // filter the card shows only the dishes that pass it, so
                        // the customer sees the same set the card was chosen for.
                        dishes: _filter
                            .apply(headDishes(
                                previews[kitchen.id] ?? const <KitchenDish>[]))
                            .take(8)
                            .toList(growable: false),
                        menu: previews[kitchen.id] ?? const <KitchenDish>[],
                        onTap: () => context.pushKitchen(kitchen.id),
                        // The strip is where a customer decides, so the control
                        // and the dish page are here and not one tap deeper. The
                        // same two actions the kitchen page uses: one copy of
                        // the rule, two places it is reached from.
                        dishQty: (String dishId) =>
                            cart.kitchenId == kitchen.id ? cart.qtyOf(dishId) : 0,
                        onDishOpen: (KitchenDish dish) =>
                            openKitchenDish(context, ref, kitchen, dish),
                        onDishAdd: kitchen.orderable
                            ? (KitchenDish dish) =>
                                addKitchenDishFromCard(context, ref, kitchen, dish)
                            : null,
                      ),
                      AppSpacing.h12,
                    ],
                    AppSpacing.h8,
                    // The way in for the other side of the marketplace: a cook
                    // who opens the app as a customer must still find this. The
                    // invitation stays for the woman who has not started; the
                    // button under it is whatever her state actually is —
                    // start, under review, her kitchen, or the rejection and
                    // how to fix it.
                    const AppCard(
                      key: ValueKey<String>('kitchens-invite'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[KitchenOwnerEntry(compact: true)],
                      ),
                    ),
                    AppSpacing.h24,
                    Text(
                      context.l10n.t('kitchenAreaOnlyNote'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// «القسم | الوحدة | السعر | المطبخ» — his four, in his order.
  ///
  /// Every option is read from the kitchens on screen, never from a static list:
  /// the category values are the `dish_sections` rows the cook picks from and the
  /// unit values are `dish_units`, so a chip can never filter to a page that has
  /// nothing behind it.
  Widget _filterBar(BuildContext context, List<Kitchen> kitchens) {
    final List<KitchenDish> all = <KitchenDish>[
      for (final Kitchen kitchen in kitchens)
        ...(ref.watch(kitchenPreviewsProvider).valueOrNull?[kitchen.id] ??
            const <KitchenDish>[]),
    ];
    final List<String> sections = DishFilter.sectionsOf(all);
    final List<String> units = DishFilter.unitsOf(all);
    return AppCard(
      key: const ValueKey<String>('kitchens-filter'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: AppDropdown<String>(
                  fieldKey: const ValueKey<String>('kitchen-filter-section'),
                  label: context.l10n.t('kitchenFilterSection'),
                  value: _filter.section ?? '',
                  items: <String>['', ...sections],
                  labelOf: (String value) =>
                      value.isEmpty ? context.l10n.t('kitchenFilterAll') : value,
                  onChanged: (String? value) => setState(
                    () => _filter = _filter.withSection(
                      value == null || value.isEmpty ? null : value,
                    ),
                  ),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: AppDropdown<String>(
                  fieldKey: const ValueKey<String>('kitchen-filter-unit'),
                  label: context.l10n.t('kitchenFilterUnit'),
                  value: _filter.unit ?? '',
                  items: <String>['', ...units],
                  labelOf: (String value) =>
                      value.isEmpty ? context.l10n.t('kitchenFilterAll') : value,
                  onChanged: (String? value) => setState(
                    () => _filter = _filter.withUnit(
                      value == null || value.isEmpty ? null : value,
                    ),
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.h8,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: AppTextField(
                  fieldKey: const ValueKey<String>('kitchen-filter-price'),
                  controller: _maxPrice,
                  label: context.l10n.t('kitchenFilterPrice'),
                  keyboardType: TextInputType.number,
                  onChanged: (String value) => setState(
                    () => _filter = _filter.withMaxPrice(
                      double.tryParse(value.trim().replaceAll(',', '.')),
                    ),
                  ),
                ),
              ),
              AppSpacing.w8,
              Expanded(
                child: AppTextField(
                  fieldKey: const ValueKey<String>('kitchen-filter-kitchen'),
                  controller: _kitchenQuery,
                  label: context.l10n.t('kitchenFilterKitchen'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (!_filter.isEmpty || _kitchenQuery.text.trim().isNotEmpty) ...<Widget>[
            AppSpacing.h8,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: GhostButton(
                key: const ValueKey<String>('kitchen-filter-clear'),
                label: context.l10n.t('kitchenFilterClear'),
                onPressed: () => setState(() {
                  _filter = const DishFilter();
                  _maxPrice.clear();
                  _kitchenQuery.clear();
                }),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The cart button in the app bar, with the count badge — the same shape the
/// grocery screen uses, so the two carts read the same.
class _KitchenCartButton extends ConsumerWidget {
  const _KitchenCartButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int count = ref.watch(kitchenCartProvider).itemCount;
    return Semantics(
      button: true,
      label: context.l10n.t('kitchenViewCart'),
      child: IconButton(
        key: const ValueKey<String>('kitchen-cart-button'),
        onPressed: () => context.pushKitchenCart(),
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(
            '$count',
            key: const ValueKey<String>('kitchen-cart-badge'),
            style: AppTextStyles.caption11(Colors.white),
          ),
          child: const Icon(Icons.shopping_cart_rounded),
        ),
      ),
    );
  }
}
