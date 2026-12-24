import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'kitchen_dish_actions.dart';
import 'widgets/kitchen_owner_entry.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens` — the home-food entry: every kitchen the operator published.
///
/// This is the screen the «أكل» tile opens. It carries the two things a
/// customer needs before tapping anything: where the kitchens are (an area, not
/// an address) and how the cart is doing.
class KitchensHomeScreen extends ConsumerWidget {
  const KitchensHomeScreen({super.key});

  static const String screenKey = 'kitchens-home-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
              data: (List<Kitchen> kitchens) {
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
                    for (final Kitchen kitchen in kitchens) ...<Widget>[
                      KitchenCard(
                        kitchen: kitchen,
                        // A unit row is never a dish of its own: the head is the
                        // tile, and its units are the choice behind it.
                        dishes: headDishes(previews[kitchen.id] ?? const <KitchenDish>[])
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
