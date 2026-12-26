import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../domain/entities/product_model.dart';
import '../providers/grocery_providers.dart';
import 'widgets/grocery_widgets.dart';

/// `/grocery` — the grocery catalogue.
///
/// Gated by `grocery_enabled`: with the flag off the router keeps the Step 2
/// placeholder for all four grocery routes, so nothing changes for a user until
/// the owner turns the flow on.
class GroceryHomeScreen extends ConsumerStatefulWidget {
  const GroceryHomeScreen({super.key});

  static const String screenKey = 'grocery-home-screen';

  @override
  ConsumerState<GroceryHomeScreen> createState() => _GroceryHomeScreenState();
}

class _GroceryHomeScreenState extends ConsumerState<GroceryHomeScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // The query outlives the screen (it is a plain StateProvider), so the field
    // must show it: an empty box over filtered results reads as a broken grid.
    _search.text = ref.read(groceryQueryProvider);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Only the settled query is written to the provider: a burst of keystrokes
  /// starts one request, not one per character.
  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final Duration wait = ref.read(groceryDebounceProvider);
    if (wait <= Duration.zero) {
      ref.read(groceryQueryProvider.notifier).state = value;
      return;
    }
    _debounce = Timer(wait, () {
      if (mounted) ref.read(groceryQueryProvider.notifier).state = value;
    });
  }

  /// Pull-to-refresh: the aisles and whichever catalogue is on screen, awaited so
  /// the indicator stays until the new rows are in the tree.
  Future<void> _refresh(String? category, String query) async {
    ref.invalidate(groceryCategoriesProvider);
    ref.invalidate(productsProvider(category));
    ref.invalidate(productSearchProvider(query));
    await (query.isEmpty
        ? ref.read(productsProvider(category).future)
        : ref.read(productSearchProvider(query).future));
  }

  @override
  Widget build(BuildContext context) {
    final String query = ref.watch(groceryQueryProvider).trim();
    final String? category = ref.watch(selectedGroceryCategoryProvider);
    final AsyncValue<List<GroceryProduct>> async = query.isEmpty
        ? ref.watch(productsProvider(category))
        : ref.watch(productSearchProvider(query));

    return ServiceScaffold(
      serviceId: 'grocery',
      title: context.l10n.t('groceryAppBarTitle'),
      screenKey: const ValueKey<String>(GroceryHomeScreen.screenKey),
      actions: const <Widget>[_CartButton()],
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // The opening line, then the search field where `/home` puts its
            // address pill: both stay pinned while the catalogue scrolls.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s12,
                AppSpacing.s16,
                0,
              ),
              child: ServicePageNote(text: context.l10n.t('home_grocery_desc')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                0,
                AppSpacing.s16,
                AppSpacing.s8,
              ),
              child: AppTextField(
                controller: _search,
                hint: 'ابحث عن منتج…',
                prefixIcon: Icons.search_rounded,
                fieldKey: const ValueKey<String>('grocery-search'),
                textInputAction: TextInputAction.search,
                onChanged: _onQueryChanged,
              ),
            ),
            const _CategoryChips(),
            Expanded(
              child: async.when(
                loading: () => const LoadingSkeleton(itemCount: 4, height: 150),
                error: (Object error, _) => ServicePageBody(
                  onRefresh: () => _refresh(category, query),
                  children: <Widget>[
                    ErrorState(
                      message: 'تعذّر تحميل المنتجات.',
                      onRetry: () {
                        ref.invalidate(productsProvider(category));
                        ref.invalidate(productSearchProvider(query));
                      },
                    ),
                  ],
                ),
                data: (List<GroceryProduct> products) {
                  // Search spans the whole catalogue, so the aisle chip still
                  // has to narrow the results — otherwise tapping it while a
                  // query is active does nothing.
                  final List<GroceryProduct> visible = category == null
                      ? products
                      : products
                          .where((GroceryProduct product) =>
                              product.categoryId == category)
                          .toList(growable: false);
                  if (visible.isEmpty) {
                    return ServicePageBody(
                      onRefresh: () => _refresh(category, query),
                      children: <Widget>[
                        EmptyState(
                          title: query.isEmpty
                              ? context.l10n.t('groceryNoProducts')
                              : context.l10n.t('groceryNoResults'),
                          message: query.isEmpty
                              ? context.l10n.t('groceryEmptyAisleHint')
                              : context.l10n.t('groceryEmptySearchHint'),
                          icon: Icons.search_off_rounded,
                        ),
                      ],
                    );
                  }
                  // One scroll view, not two: the grid shrinks into the shared
                  // list, so a pull anywhere on the page refreshes the catalogue.
                  return ServicePageBody(
                    onRefresh: () => _refresh(category, query),
                    children: <Widget>[
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: EdgeInsets.zero,
                        // Three across at 390: a shelf of six visible at once,
                        // which is what browsing needs. Two across showed two
                        // cards and a lot of white space around a 10-pound item.
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: AppSpacing.s8,
                          crossAxisSpacing: AppSpacing.s8,
                          mainAxisExtent: 196,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (BuildContext context, int index) {
                          final GroceryProduct product = visible[index];
                          return GroceryProductCard(
                            product: product,
                            onTap: () => context.pushGroceryProduct(product.id),
                            onAdd: product.available
                                ? () {
                                    ref
                                        .read(groceryCartProvider.notifier)
                                        .add(product);
                                    AppToast.success(
                                        context, 'أُضيف ${product.name} للسلة');
                                  }
                                : null,
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChips extends ConsumerWidget {
  const _CategoryChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? selected = ref.watch(selectedGroceryCategoryProvider);
    final AsyncValue<List<GroceryCategory>> categories =
        ref.watch(groceryCategoriesProvider);

    // Wrapped, not scrolled sideways: a horizontal list at rest leaves the last
    // chip half-visible at the edge, which reads as a layout bug rather than as
    // "there is more". A Wrap shows every aisle, on as many lines as it needs.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: categories.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        // A button that said «إعادة تحميل الأقسام» and nothing else read as a
        // command, not as the failure it was: nothing told the reader that the
        // aisles had failed to load, so there was no reason to press it.
        error: (Object error, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.error_outline_rounded,
                    size: 18, color: AppColors.danger),
                AppSpacing.w8,
                const Text('تعذّر تحميل الأقسام'),
                TextButton(
                  key: const ValueKey<String>('grocery-categories-retry'),
                  onPressed: () => ref.invalidate(groceryCategoriesProvider),
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
        data: (List<GroceryCategory> list) {
          // One row that scrolls, with the trailing edge faded: the aisle that
          // does not fit is seen going soft, which reads as «more this way». A
          // hard cut at the edge reads as a broken layout, and a Wrap of nine
          // aisles costs four rows of the first screen before any product.
          return ShaderMask(
            shaderCallback: (Rect bounds) => const LinearGradient(
              // The app is RTL, so the list runs right to left and the edge
              // that hides an aisle is the left one.
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: <Color>[Colors.transparent, Colors.black, Colors.black],
              stops: <double>[0, 0.08, 1],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: SizedBox(
              height: 40,
              child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                  child: ChoiceChip(
                    key: const ValueKey<String>('grocery-category-all'),
                    label: const Text('الكل'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                    selected: selected == null,
                    onSelected: (_) => ref
                        .read(selectedGroceryCategoryProvider.notifier)
                        .state = null,
                  ),
                ),
                for (final GroceryCategory category in list)
                  Padding(
                    padding:
                        const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                    child: ChoiceChip(
                      key: ValueKey<String>('grocery-category-${category.id}'),
                      avatar: Icon(groceryIcon(category.icon), size: 16),
                      label: Text(category.name),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                      selected: selected == category.id,
                      onSelected: (_) => ref
                          .read(selectedGroceryCategoryProvider.notifier)
                          .state = selected == category.id ? null : category.id,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CartButton extends ConsumerWidget {
  const _CartButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int count = ref.watch(groceryCartProvider).itemCount;
    return Semantics(
      button: true,
      label: count == 0
          ? 'السلة فارغة'
          : context.l10n.plural('cartItemsCount', count),
      child: IconButton(
        key: const ValueKey<String>('grocery-cart-button'),
        onPressed: () => context.pushCart(),
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text(
            '$count',
            key: const ValueKey<String>('grocery-cart-badge'),
            style: AppTextStyles.caption11(Colors.white),
          ),
          child: const Icon(Icons.shopping_cart_rounded),
        ),
      ),
    );
  }
}
