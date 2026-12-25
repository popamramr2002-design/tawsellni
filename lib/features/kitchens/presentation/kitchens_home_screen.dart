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
import '../../../../core/format/numbers.dart';
import '../domain/entities/kitchen_filter.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_filter_sheet.dart';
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
    final KitchenBrowseFilter filter = ref.watch(kitchenBrowseFilterProvider);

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
          // The filter sits above the list, not behind a menu: «محشي تحت ١٠٠ من
          // مطبخ قريب» is meant to be two taps, and a filter nobody sees is a
          // filter nobody uses.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.s16,
              AppSpacing.s8,
              AppSpacing.s16,
              0,
            ),
            child: _FilterBar(filter: filter),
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
                // The dishes decide which kitchens survive: a kitchen is here
                // because one of its dishes answered the question, and the card
                // shows those dishes rather than the whole menu.
                final List<({Kitchen kitchen, List<KitchenDish> dishes})> shown =
                    <({Kitchen kitchen, List<KitchenDish> dishes})>[
                  for (final Kitchen kitchen in kitchens)
                    if (filter.kitchenId == null || filter.kitchenId == kitchen.id)
                      (
                        kitchen: kitchen,
                        dishes: filter.isEmpty
                            ? (previews[kitchen.id] ?? const <KitchenDish>[])
                            : filter.apply(previews[kitchen.id] ?? const <KitchenDish>[]),
                      ),
                ].where((({Kitchen kitchen, List<KitchenDish> dishes}) row) =>
                    !filter.isEmpty ? row.dishes.isNotEmpty : true).toList();

                if (!filter.isEmpty && shown.isEmpty) {
                  return ServicePageBody(
                    onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                    children: <Widget>[
                      EmptyState(
                        title: context.l10n.t('kitchenFilterEmpty'),
                        message: context.l10n.t('kitchenFilterEmptyHint'),
                        icon: Icons.filter_alt_off_rounded,
                        actionLabel: context.l10n.t('kitchenFilterClear'),
                        onAction: () => ref.read(kitchenBrowseFilterProvider.notifier).state =
                            const KitchenBrowseFilter(),
                      ),
                    ],
                  );
                }

                return ServicePageBody(
                  onRefresh: () async => ref.invalidate(kitchensProvider(null)),
                  children: <Widget>[
                    for (final ({Kitchen kitchen, List<KitchenDish> dishes}) row in shown) ...<Widget>[
                      KitchenCard(
                        kitchen: row.kitchen,
                        dishes: row.dishes,
                        onTap: () => context.pushKitchen(row.kitchen.id),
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

/// The button that opens the filter, and what is currently narrowing the list.
///
/// It says the count when something is active and how much is showing, because a
/// filtered list that looks like an empty shop is worse than no filter at all.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.filter});

  final KitchenBrowseFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Kitchen>> kitchens = ref.watch(kitchensProvider(null));
    final Map<String, List<KitchenDish>> previews =
        ref.watch(kitchenPreviewsProvider).valueOrNull ??
            const <String, List<KitchenDish>>{};

    final int dishCount = filter.isEmpty
        ? 0
        : previews.values
            .fold<int>(0, (int sum, List<KitchenDish> dishes) => sum + filter.apply(dishes).length);

    return Row(
      children: <Widget>[
        OutlinedButton.icon(
          key: const ValueKey<String>('kitchen-filter-button'),
          onPressed: () async {
            final KitchenBrowseFilter? next = await KitchenFilterSheet.show(
              context,
              initial: filter,
              kitchens: kitchens.valueOrNull ?? const <Kitchen>[],
            );
            if (next == null) return;
            ref.read(kitchenBrowseFilterProvider.notifier).state = next;
          },
          icon: const Icon(Icons.tune_rounded, size: 18),
          // The theme makes every button full-width, which is right for a form
          // action and wrong inside a Row: without this the button asks for
          // infinite width and the bar cannot lay out at all.
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
          label: Text(
            filter.isEmpty
                ? context.l10n.t('kitchenFilterButton')
                : '${context.l10n.t('kitchenFilterButton')} (${Numbers.number(filter.activeCount)})',
          ),
        ),
        AppSpacing.w12,
        Expanded(
          child: Text(
            filter.isEmpty
                ? ''
                : context.l10n.t('kitchenFilterSummary', <String, Object?>{
                    'kitchens': Numbers.number(
                      previews.entries
                          .where((MapEntry<String, List<KitchenDish>> e) =>
                              (filter.kitchenId == null || filter.kitchenId == e.key) &&
                              filter.apply(e.value).isNotEmpty)
                          .length,
                    ),
                    'dishes': Numbers.number(dishCount),
                  }),
            key: const ValueKey<String>('kitchen-filter-summary'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ),
      ],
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
