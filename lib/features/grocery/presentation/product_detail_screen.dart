import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/quantity_stepper.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/product_model.dart';
import '../providers/grocery_providers.dart';
import 'widgets/grocery_widgets.dart';

/// `/grocery/product/:id` — one product with its quantity picker.
class GroceryProductDetailScreen extends ConsumerStatefulWidget {
  const GroceryProductDetailScreen({super.key, required this.productId});

  static const String screenKey = 'grocery-product-screen';

  final String productId;

  @override
  ConsumerState<GroceryProductDetailScreen> createState() =>
      _GroceryProductDetailScreenState();
}

class _GroceryProductDetailScreenState extends ConsumerState<GroceryProductDetailScreen> {
  int _qty = 1;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<GroceryProduct?> async = ref.watch(productByIdProvider(widget.productId));

    return Scaffold(
      key: const ValueKey<String>(GroceryProductDetailScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تفاصيل المنتج'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 90),
          error: (Object error, _) => ErrorState(
            message: context.l10n.t('productLoadFailed'),
            onRetry: () => ref.invalidate(productByIdProvider(widget.productId)),
          ),
          data: (GroceryProduct? product) {
            if (product == null) {
              return EmptyState(
                title: context.l10n.t('productUnavailable'),
                message: context.l10n.t('productUnavailableBody'),
                icon: Icons.remove_shopping_cart_rounded,
              );
            }
            return _body(product);
          },
        ),
      ),
    );
  }

  Widget _body(GroceryProduct product) {
    final int ceiling = product.maxQuantity == 0 ? 99 : product.maxQuantity;
    final int qty = _qty.clamp(1, ceiling).toInt();
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: AppSpacing.page,
            children: <Widget>[
              GroceryImage(url: product.imageUrl, height: 200),
              AppSpacing.h16,
              Text(
                product.name,
                key: const ValueKey<String>('product-name'),
                style: AppTextStyles.h2(AppColors.textPrimary),
              ),
              if (product.categoryName.isNotEmpty) ...<Widget>[
                AppSpacing.h4,
                Text(product.categoryName, style: AppTextStyles.caption11(AppColors.textSecondary)),
              ],
              if (product.description != null) ...<Widget>[
                AppSpacing.h12,
                Text(
                  product.description!,
                  key: const ValueKey<String>('product-description'),
                  style: AppTextStyles.body13(AppColors.textSecondary),
                ),
              ],
              AppSpacing.h16,
              Row(
                children: <Widget>[
                  Text(
                    groceryMoney(product.price),
                    key: const ValueKey<String>('product-price'),
                    style: AppTextStyles.h2(AppColors.textPrimary),
                  ),
                  AppSpacing.w8,
                  Text('/ ${product.unit}', style: AppTextStyles.body13(AppColors.textSecondary)),
                  const Spacer(),
                  if (!product.available)
                    Flexible(
                      child: Text(
                        'غير متوفر حاليًا',
                        key: const ValueKey<String>('product-unavailable'),
                        maxLines: 2,
                        textAlign: TextAlign.end,
                        style: AppTextStyles.caption11(AppColors.danger),
                      ),
                    ),
                ],
              ),
              AppSpacing.h16,
              AppCard(
                child: Row(
                  children: <Widget>[
                    Text('الكمية', style: AppTextStyles.h4(AppColors.textPrimary)),
                    const Spacer(),
                    QuantityStepper(
                      value: qty,
                      min: 1,
                      max: ceiling,
                      unit: product.unit,
                      compact: true,
                      onChanged: (int next) => setState(() => _qty = next),
                    ),
                  ],
                ),
              ),
              AppSpacing.h24,
              _RelatedProducts(product: product),
              const SizedBox(height: 100),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s8,
            AppSpacing.s16,
            AppSpacing.s16,
          ),
          child: PrimaryButton(
            key: const ValueKey<String>('product-add-cta'),
            label: 'أضف للسلة ${groceryMoney(product.price * qty)}',
            icon: Icons.add_shopping_cart_rounded,
            enabled: product.available,
            onPressed: product.available
                ? () {
                    ref.read(groceryCartProvider.notifier).add(product, qty: qty);
                    AppToast.success(context, 'أُضيف ${product.name} للسلة');
                  }
                : null,
          ),
        ),
      ],
    );
  }
}

class _RelatedProducts extends ConsumerWidget {
  const _RelatedProducts({required this.product});

  final GroceryProduct product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<GroceryProduct>> related =
        ref.watch(productsProvider(product.categoryId));
    final List<GroceryProduct> items = related.valueOrNull
            ?.where((GroceryProduct item) => item.id != product.id)
            .take(4)
            .toList() ??
        const <GroceryProduct>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('منتجات مشابهة', style: AppTextStyles.h3(AppColors.textPrimary)),
        AppSpacing.h8,
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => AppSpacing.w8,
            itemBuilder: (BuildContext context, int index) {
              final GroceryProduct item = items[index];
              return SizedBox(
                width: 130,
                child: AppCard(
                  key: ValueKey<String>('related-product-${item.id}'),
                  padding: const EdgeInsets.all(AppSpacing.s8),
                  onTap: () => context.pushGroceryProduct(item.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      GroceryImage(url: item.imageUrl, height: 64),
                      AppSpacing.h4,
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption11(AppColors.textPrimary),
                      ),
                      const Spacer(),
                      Text(groceryMoney(item.price), style: AppTextStyles.body13(AppColors.textPrimary)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
