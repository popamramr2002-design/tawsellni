import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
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

  @override
  Widget build(BuildContext context) {
    final String query = ref.watch(groceryQueryProvider).trim();
    final String? category = ref.watch(selectedGroceryCategoryProvider);
    final AsyncValue<List<GroceryProduct>> async = query.isEmpty
        ? ref.watch(productsProvider(category))
        : ref.watch(productSearchProvider(query));

    return Scaffold(
      key: const ValueKey<String>(GroceryHomeScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('طازة — سوبر ماركت'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: const <Widget>[_CartButton()],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s12,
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
                error: (Object error, _) => ErrorState(
                  message: 'تعذّر تحميل المنتجات.',
                  onRetry: () {
                    ref.invalidate(productsProvider(category));
                    ref.invalidate(productSearchProvider(query));
                  },
                ),
                data: (List<GroceryProduct> products) {
                  // Search spans the whole catalogue, so the aisle chip still
                  // has to narrow the results — otherwise tapping it while a
                  // query is active does nothing.
                  final List<GroceryProduct> visible = category == null
                      ? products
                      : products
                          .where((GroceryProduct product) => product.categoryId == category)
                          .toList(growable: false);
                  if (visible.isEmpty) {
                    return EmptyState(
                      title: query.isEmpty ? 'لا منتجات في هذا القسم' : 'لا نتائج للبحث',
                      message: query.isEmpty
                          ? 'جرّب قسمًا آخر، أو عُد لاحقًا بعد تحديث المتجر.'
                          : 'جرّب كلمة أخرى، أو اختر «الكل» للبحث في كل الأقسام.',
                      icon: Icons.search_off_rounded,
                    );
                  }
                  return GridView.builder(
                    padding: AppSpacing.page,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: AppSpacing.s12,
                      crossAxisSpacing: AppSpacing.s12,
                      mainAxisExtent: 214,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (BuildContext context, int index) {
                      final GroceryProduct product = visible[index];
                      return GroceryProductCard(
                        product: product,
                        onTap: () => context.pushGroceryProduct(product.id),
                        onAdd: product.available
                            ? () {
                                ref.read(groceryCartProvider.notifier).add(product);
                                AppToast.success(context, 'أُضيف ${product.name} للسلة');
                              }
                            : null,
                      );
                    },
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
    final AsyncValue<List<GroceryCategory>> categories = ref.watch(groceryCategoriesProvider);

    return SizedBox(
      height: 46,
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
        error: (Object error, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey<String>('grocery-categories-retry'),
              onPressed: () => ref.invalidate(groceryCategoriesProvider),
              child: const Text('إعادة تحميل الأقسام'),
            ),
          ),
        ),
        data: (List<GroceryCategory> list) {
          return ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
            children: <Widget>[
              Padding(
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                child: ChoiceChip(
                  key: const ValueKey<String>('grocery-category-all'),
                  label: const Text('الكل'),
                  selected: selected == null,
                  onSelected: (_) =>
                      ref.read(selectedGroceryCategoryProvider.notifier).state = null,
                ),
              ),
              for (final GroceryCategory category in list)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                  child: ChoiceChip(
                    key: ValueKey<String>('grocery-category-${category.id}'),
                    avatar: Icon(groceryIcon(category.icon), size: 16),
                    label: Text(category.name),
                    selected: selected == category.id,
                    onSelected: (_) => ref
                        .read(selectedGroceryCategoryProvider.notifier)
                        .state = selected == category.id ? null : category.id,
                  ),
                ),
            ],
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
      label: count == 0 ? 'السلة فارغة' : 'السلة، $count منتج',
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
