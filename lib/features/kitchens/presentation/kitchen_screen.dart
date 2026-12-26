import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_cart.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'kitchen_dish_actions.dart';
import 'widgets/kitchen_widgets.dart';

/// One kitchen's page: who she is, the area (never the address), the facts that
/// decide an order, and her menu grouped by section with a per-dish add control.
///
/// The header is deliberately plain: a photograph, a name, a sentence about the
/// food. There is no rating, no review count and no "popular" badge, because the
/// app has no such data and inventing one would be a lie to a neighbour.
class KitchenScreen extends ConsumerStatefulWidget {
  const KitchenScreen({super.key, required this.kitchenId, this.openDishId});

  final String kitchenId;

  /// A dish to open as soon as the menu is on screen, from the shareable
  /// `/kitchens/k/:id/dish/:dishId` URL. Null when the screen was opened
  /// normally, which is the usual case.
  final String? openDishId;

  static const String screenKey = 'kitchen-screen';

  @override
  ConsumerState<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends ConsumerState<KitchenScreen> {
  /// The section the customer is filtering by, or null for the whole menu.
  ///
  /// The sections come from the menu the kitchen actually has, in the order the
  /// menu lists them: there is no separate taxonomy to drift from the dishes.
  String? _section;

  String get kitchenId => widget.kitchenId;

  /// The dish the URL asked for, once it has been opened. Without this the
  /// sheet would reopen on every rebuild.
  String? _openedDishId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openDishFromRoute());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _openDishFromRoute();
  }

  /// Opens the dish the URL names, once, when its data has arrived. A deep link
  /// is the only caller: an ordinary tap opens the sheet from the tile.
  void _openDishFromRoute() {
    final String? wanted = widget.openDishId;
    if (wanted == null || wanted.isEmpty || _openedDishId == wanted) return;
    if (!mounted) return;
    final Kitchen? kitchen = ref.read(kitchenProvider(kitchenId)).valueOrNull;
    final List<KitchenDish>? dishes =
        ref.read(kitchenDishesProvider(kitchenId)).valueOrNull;
    if (kitchen == null || dishes == null) return;
    final KitchenDish? dish =
        dishes.where((KitchenDish d) => d.id == wanted).firstOrNull;
    if (dish == null) return;
    _openedDishId = wanted;
    unawaited(_openDish(kitchen, dish, fromLink: true));
  }

  /// The dish page, over the menu. [fromLink] closes back to the kitchen's own
  /// URL so the address bar matches what is on screen after the sheet goes.
  ///
  /// The sheet and the cart behind it belong to `kitchen_dish_actions.dart`: the
  /// strip inside a kitchen card opens the same sheet and adds the same way, and
  /// two copies of that rule would drift apart.
  Future<void> _openDish(Kitchen kitchen, KitchenDish dish,
      {bool fromLink = false}) async {
    await openKitchenDish(context, ref, kitchen, dish);
    if (!mounted) return;
    if (fromLink) context.go(AppRoutes.kitchen(kitchenId));
  }

  @override
  void didUpdateWidget(KitchenScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different kitchen is a different menu; a section from the last one
    // would filter to nothing and read as an empty kitchen.
    if (oldWidget.kitchenId != widget.kitchenId) _section = null;
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Kitchen?> kitchen = ref.watch(kitchenProvider(kitchenId));
    final AsyncValue<List<KitchenDish>> dishes =
        ref.watch(kitchenDishesProvider(kitchenId));

    return ServiceScaffold(
      serviceId: 'kitchens',
      title: kitchen.valueOrNull?.name ?? context.l10n.t('kitchenListTitle'),
      screenKey: const ValueKey<String>(KitchenScreen.screenKey),
      actions: <Widget>[
        Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? child) {
            final int count = ref.watch(kitchenCartProvider).itemCount;
            return IconButton(
              key: const ValueKey<String>('kitchen-cart-button'),
              onPressed: () => context.pushKitchenCart(),
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text(
                  '$count',
                  style: AppTextStyles.caption11(Colors.white),
                ),
                child: const Icon(Icons.shopping_cart_rounded),
              ),
            );
          },
        ),
      ],
      body: kitchen.when(
        loading: () => const LoadingSkeleton(itemCount: 3, height: 180),
        error: (Object error, _) => Padding(
          padding: AppSpacing.page,
          child: ErrorState(
            message: kitchenErrorText(
              context,
              error is KitchenException ? error.code : 'generic',
            ),
            onRetry: () => ref.invalidate(kitchenProvider(kitchenId)),
          ),
        ),
        data: (Kitchen? value) {
          if (value == null) {
            return Padding(
              padding: AppSpacing.page,
              child: ErrorState(
                title: context.l10n.t('kitchenNotFoundTitle'),
                message: context.l10n.t('kitchenNotFoundBody'),
              ),
            );
          }
          return ServicePageBody(
            onRefresh: () async {
              ref.invalidate(kitchenProvider(kitchenId));
              ref.invalidate(kitchenDishesProvider(kitchenId));
            },
            children: <Widget>[
              _Header(kitchen: value),
              AppSpacing.h16,
              ..._menu(context, ref, value, dishes),
              AppSpacing.h24,
            ],
          );
        },
      ),
    );
  }

  List<Widget> _menu(
    BuildContext context,
    WidgetRef ref,
    Kitchen kitchen,
    AsyncValue<List<KitchenDish>> dishes,
  ) {
    return dishes.when(
      loading: () => <Widget>[const LoadingSkeleton(itemCount: 4, height: 76)],
      error: (Object error, _) => <Widget>[
        ErrorState(
          message: kitchenErrorText(
              context, kitchenReadErrorCode(error, oneKitchen: true)),
          onRetry: () => ref.invalidate(kitchenDishesProvider(kitchenId)),
        ),
      ],
      data: (List<KitchenDish> list) {
        if (list.isEmpty) {
          return <Widget>[
            EmptyState(
              title: context.l10n.t('kitchenDishesEmpty'),
              message: context.l10n.t('kitchenListEmptyHint'),
              icon: Icons.rice_bowl_rounded,
            ),
          ];
        }
        // Units are rows, not dishes: the menu lists the head of each dish and
        // keeps the rest for the choice behind it.
        final List<KitchenDish> heads = headDishes(list);
        final Map<String, List<KitchenDish>> all = groupDishes(heads);
        final List<String> sections = all.keys
            .where((String key) => key.isNotEmpty)
            .toList(growable: false);
        // A section that is no longer on the menu cannot stay selected.
        final String? selected =
            _section != null && all.containsKey(_section) ? _section : null;
        final Map<String, List<KitchenDish>> grouped = selected == null
            ? all
            : <String, List<KitchenDish>>{selected: all[selected]!};
        final KitchenCart cart = ref.watch(kitchenCartProvider);
        return <Widget>[
          // Chips only when there is a choice to make: a filter with one option
          // is furniture.
          if (sections.length > 1) ...<Widget>[
            _SectionChips(
              sections: sections,
              selected: selected,
              onSelect: (String? value) => setState(() => _section = value),
            ),
            AppSpacing.h12,
          ],
          for (final MapEntry<String, List<KitchenDish>> section
              in grouped.entries) ...<Widget>[
            if (section.key.isNotEmpty) ...<Widget>[
              Text(
                section.key,
                style: AppTextStyles.h3(AppColors.textPrimary),
              ),
              AppSpacing.h8,
            ],
            for (final KitchenDish dish in section.value) ...<Widget>[
              Builder(
                builder: (BuildContext _) {
                  final List<KitchenDish> units = dishUnits(list, dish);
                  return DishTile(
                    dish: dish,
                    unitCount: units.length,
                    fromPrice: units.length > 1 ? lowestPrice(units) : null,
                    qty: cart.kitchenId == kitchen.id ? cart.qtyOf(dish.id) : 0,
                    // The body of the tile opens the dish page; the control
                    // still adds without it — one tap for a dish sold one way,
                    // the unit sheet when there is a real choice. A dish that is
                    // sold out keeps both: she can still show what it is, only
                    // ordering is gone.
                    onOpen: () => _openDish(kitchen, dish),
                    onAdd: kitchen.orderable
                        ? () =>
                            addKitchenDishFromCard(context, ref, kitchen, dish)
                        : null,
                    onIncrement: () => ref
                        .read(kitchenCartProvider.notifier)
                        .increment(dish.id),
                    onDecrement: () => ref
                        .read(kitchenCartProvider.notifier)
                        .decrement(dish.id),
                  );
                },
              ),
              AppSpacing.h8,
            ],
            AppSpacing.h8,
          ],
        ];
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.kitchen});

  final Kitchen kitchen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Her face, not a plate: the portrait takes the cover's place when she
        // has one, and the cover is the fallback rather than a hole.
        // Same rule as the card: no photo, no 180-point hole. A kitchen with
        // neither a portrait nor a cover starts at its status and its name.
        if ((kitchen.cookPortraitUrl ?? kitchen.coverUrl ?? '')
            .trim()
            .isNotEmpty)
          KitchenImage(
            url: kitchen.cookPortraitUrl ?? kitchen.coverUrl,
            height: 180,
            key: const ValueKey<String>('kitchen-portrait'),
            fallbackLabel: kitchen.name,
          ),
        AppSpacing.h12,
        // The name is the app bar's, once. Printing it again 200 pixels lower
        // read as a template that forgot to delete a heading, and the app bar is
        // where the back button lives, so the app bar keeps it.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            _StatusChip(kitchen: kitchen),
            AppSpacing.w8,
            Flexible(child: _RatingRow(kitchenId: kitchen.id)),
          ],
        ),
        if (kitchen.description.isNotEmpty) ...<Widget>[
          AppSpacing.h4,
          Text(
            kitchen.description,
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
        ],
        AppSpacing.h12,
        // The facts read as four separate facts, not as one paragraph. The
        // pairs keep their own alignment (label one side, value the other);
        // what changed is only the room between them.
        AppCard(
          child: Column(
            children: <Widget>[
              _Row(
                label: context.l10n.t('kitchenAddressLabel'),
                value: kitchen.area,
                valueKey: 'kitchen-header-area',
              ),
              // A minimum of zero is not information: it printed «أقل طلب 0.00 ج.م»
              // on every kitchen that has none, which reads as a rule that is not
              // there. Same rule as the service fee: a zero line is hidden.
              if (kitchen.minOrder > 0) ...<Widget>[
                AppSpacing.h12,
                _Row(
                  label: context.l10n.t('kitchenMinOrder'),
                  value: kitchenMoney(kitchen.minOrder),
                  valueKey: 'kitchen-header-min',
                ),
              ],
              AppSpacing.h12,
              _Row(
                label: context.l10n.t('kitchenDeliveryFee'),
                value: kitchenMoney(kitchen.deliveryFee),
                valueKey: 'kitchen-header-fee',
              ),
              if (kitchen.prepMinutes > 0) ...<Widget>[
                AppSpacing.h12,
                _Row(
                  label: context.l10n.t('kitchenPrep'),
                  value:
                      '${kitchen.prepMinutes} ${context.l10n.t('kitchenMinutes')}',
                  valueKey: 'kitchen-header-prep',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The kitchen's rating, or the fact that there is none.
///
/// Three states, and the middle one is the honest one today: no ratings yet is
/// information and gets a sentence, a read that failed gets nothing at all
/// (a failure is not a zero), and only a real count prints a number. The table
/// behind this is not readable from the app; the number comes from
/// `kitchen_rating(uuid)`, which returns a count and an average and nobody's
/// identity.
class _RatingRow extends ConsumerWidget {
  const _RatingRow({required this.kitchenId});

  final String kitchenId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<KitchenRating> rating =
        ref.watch(kitchenRatingProvider(kitchenId));
    final KitchenRating? value = rating.valueOrNull;
    if (rating.hasError || value == null) return const SizedBox.shrink();
    if (!value.hasRatings) {
      return Text(
        context.l10n.t('kitchenRatingEmpty'),
        key: const ValueKey<String>('kitchen-rating-empty'),
        style: AppTextStyles.caption11(AppColors.textSecondary),
      );
    }
    return Row(
      key: const ValueKey<String>('kitchen-rating'),
      children: <Widget>[
        Icon(Icons.star_rounded, size: 16, color: AppColors.warning),
        AppSpacing.w4,
        Text(
          context.l10n.t('kitchenRatingSummary', <String, Object?>{
            // Not `count`: the l10n resolver treats that name as a number for
            // grouping and would cast this String and throw.
            'avg': Numbers.number(value.avgStars!, decimals: 1),
            'ratings': Numbers.number(value.count),
            // The scale is a number too: typed by hand it stayed Latin while
            // `avg` followed the reader's numeral setting.
            'scale': Numbers.number(5),
          }),
          style: AppTextStyles.body13(),
        ),
      ],
    );
  }
}

/// Open or closed, in one word, on the header where it is looked for.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.kitchen});

  final Kitchen kitchen;

  @override
  Widget build(BuildContext context) {
    final bool open = kitchen.isOpen;
    final Color background = open ? AppColors.successBg : AppColors.dangerBg;
    final Color foreground = open ? AppColors.success : AppColors.danger;
    return Container(
      key: const ValueKey<String>('kitchen-status-chip'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        kitchenStatusLabel(context, kitchen),
        style: AppTextStyles.caption11(foreground),
      ),
    );
  }
}

/// The sections this menu actually has, as chips, scrolling sideways so 320
/// wide never clips one.
class _SectionChips extends StatelessWidget {
  const _SectionChips({
    required this.sections,
    required this.selected,
    required this.onSelect,
  });

  final List<String> sections;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey<String>('kitchen-section-chips'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final String? value in <String?>[null, ...sections]) ...<Widget>[
            ChoiceChip(
              key: ValueKey<String>('kitchen-section-${value ?? 'all'}'),
              label: Text(value ?? context.l10n.t('kitchenFilterAll')),
              selected: selected == value,
              onSelected: (_) => onSelect(value),
            ),
            AppSpacing.w8,
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.label, required this.value, required this.valueKey});

  final String label;
  final String value;
  final String valueKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(label,
              style: AppTextStyles.caption11(AppColors.textSecondary)),
        ),
        Text(
          value,
          key: ValueKey<String>(valueKey),
          style: AppTextStyles.body13(),
        ),
      ],
    );
  }
}
