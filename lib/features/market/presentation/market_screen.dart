import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../grocery/providers/grocery_providers.dart';
import '../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;
import '../../rider_orders/presentation/providers/order_providers.dart';
import '../data/delivery_quote.dart';
import '../data/market_zones.dart';
import '../domain/entities/market_models.dart';
import 'cart_sheet.dart';
import 'providers/market_providers.dart';
import 'widgets/product_card.dart';
import '../../navigation/widgets/service_page.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/format/numbers.dart';

/// ماركت طازة: category chips, instant search, horizontal strips per category,
/// persistent cart bar and a cart sheet that turns into a delivery request.
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key});

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  final TextEditingController _search = TextEditingController();
  String? _expandedCategory;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add(MarketProduct product) {
    ref.read(cartProvider.notifier).add(product);
    showAppSnack(context, '${product.name} — تمت الإضافة إلى السلة');
  }

  Future<void> _openCart(
    MarketZone zone, {
    required double fee,
    required bool outside,
    DeliveryQuote? quote,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) =>
          CartSheet(zone: zone, fee: fee, outsideRegion: outside, quote: quote),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GeoPoint? pickup = ref.watch(orderDraftProvider).pickup;
    final MarketZone? covering = MarketZones.zoneFor(pickup);
    // Outside every region the customer is served by the nearest one — the
    // server prices the distance from that region's centre — so its minimum
    // basket applies too. The fee itself comes from `delivery_quote`.
    final MarketZone? zone = covering ?? MarketZones.nearest(pickup);
    final DeliveryQuote? quote = ref.watch(deliveryQuoteProvider).valueOrNull;
    final bool outside = covering == null;
    final bool beyondMax = quote?.beyondMax ?? false;
    // The fee is the server's answer; the region's own fee is only what is
    // shown while there is no server to ask.
    final double fee = quote?.fee ?? zone?.deliveryFee ?? 0;
    if (zone == null || beyondMax) {
      // Opening طازة from a saved link or the cart bar in a region the admin
      // did not enable must explain why instead of showing products that cannot
      // be delivered.
      return ServiceScaffold(
        serviceId: 'market',
        title: context.l10n.t('drawer_market'),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('market-home-btn'),
            tooltip: context.l10n.t('homeTitle'),
            onPressed: () => context.go(AppRoutes.home),
            icon: const Icon(Icons.home_rounded),
          ),
        ],
        body: StateViews.empty(
          title: beyondMax
              ? context.l10n.t('marketBeyondMaxTitle')
              : context.l10n.t('marketUnavailableTitle'),
          message: MarketZones.activeNames.isEmpty
              ? 'خدمة طازة غير مفعّلة حاليًا. جرّب لاحقًا.'
              : beyondMax
                  ? '${context.l10n.t('marketBeyondMaxFee', <String, Object?>{
                        'max': quote?.maxKm?.fmt(0) ?? '',
                        'distance': quote?.distanceKm?.fmt(2) ?? '',
                      })} ${context.l10n.t('marketBeyondMaxPick')}'
                  : 'خدمة طازة تعمل حاليًا داخل: ${MarketZones.activeNames}. '
                      'اختر نقطة التقاء داخل إحدى هذه المناطق من الرئيسية ثم افتح طازة.',
          icon: Icons.storefront_outlined,
          actionLabel: 'اختيار منطقة أخرى',
          onAction: () => context.go(AppRoutes.home),
        ),
      );
    }
    final AsyncValue<List<MarketCategory>> categories = ref.watch(marketCategoriesProvider);
    final AsyncValue<List<MarketProduct>> catalogue = ref.watch(marketCatalogueProvider);
    final List<MarketProduct> visible = ref.watch(visibleMarketProductsProvider);
    final Map<String, List<MarketProduct>> grouped = ref.watch(productsByCategoryProvider);
    final MarketCart cart = ref.watch(cartProvider);
    final String? selectedCategory = ref.watch(selectedMarketCategoryProvider);

    return ServiceScaffold(
      serviceId: 'market',
      title: context.l10n.t('drawer_market'),
      body: SafeArea(
        bottom: false,
        // Same page rhythm as `/home`. The cart bar floats over the list, so the
        // list keeps room for it instead of the bar covering the last row.
        child: ServicePageBody(
          onRefresh: () async {
            ref.invalidate(marketCatalogueProvider);
            await ref.read(marketCatalogueProvider.future);
          },
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            cart.isEmpty ? 24 : 140,
          ),
          children: <Widget>[
            // ---------- header ----------
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                gradient: AppColors.headerGradient,
                borderRadius: AppRadius.lgAll,
                boxShadow: AppShadow.card,
              ),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.s8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: AppRadius.smAll,
                        ),
                        child: const Icon(Icons.storefront_rounded, color: Colors.white),
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'ماركت طازة — ${zone.name}',
                              style: const TextStyle(
                                fontFamily: AppTextStyles.fontFamily,
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Row(
                              children: <Widget>[
                                const Icon(Icons.timer_outlined, size: 13, color: Colors.white70),
                                AppSpacing.w4,
                                Flexible(
                                  child: Text(
                                    outside
                                        ? '${context.l10n.t('marketOutsideHeader', <String, Object?>{'fee': fee.fmt(0)})}'
                                            '${quote?.distanceKm != null ? ' • ${context.l10n.t('unitKm', <String, Object?>{'value': quote!.distanceKm!.fmt(2)})}' : ''}'
                                        : context.l10n.t('marketInsideHeader', <String, Object?>{
                                            'zone': zone.name,
                                            'fee': fee.fmt(0),
                                          }),
                                    style: const TextStyle(
                                      fontFamily: AppTextStyles.fontFamily,
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          IconButton.filledTonal(
                            onPressed: () => _openCart(zone, fee: fee, outside: outside, quote: quote),
                            // Follows the surface token: a hard-coded white button
                            // left a white-on-white icon in dark mode.
                            style: IconButton.styleFrom(backgroundColor: AppColors.surface),
                            icon: Icon(Icons.shopping_bag_rounded, color: AppColors.primaryDark),
                          ),
                          if (cart.count > 0)
                            Positioned(
                              top: -4,
                              left: -4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s6, vertical: AppSpacing.s2),
                                decoration: BoxDecoration(
                                  color: AppColors.danger,
                                  borderRadius: AppRadius.pillAll,
                                  border: Border.all(color: Colors.white, width: 1.5),
                                ),
                                child: Text(
                                  '${cart.count}',
                                  style: const TextStyle(
                                    fontFamily: AppTextStyles.fontFamily,
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  AppSpacing.h12,
                  TextField(
                    controller: _search,
                    onChanged: (String value) =>
                        ref.read(marketSearchProvider.notifier).state = value,
                    decoration: InputDecoration(
                      hintText: 'ابحث عن منتج أو قسم...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      // Was `Colors.white`: in dark mode the theme drew white-ish
                      // text on that white fill, so the search field looked empty.
                      fillColor: AppColors.surface,
                      hintStyle: TextStyle(color: AppColors.textSecondary),
                      isDense: true,
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _search.clear();
                                ref.read(marketSearchProvider.notifier).state = '';
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
            AppSpacing.h12,
            // ---------- category chips ----------
            SizedBox(
              height: 42,
              child: categories.when(
                loading: () => const SkeletonList(itemCount: 1, height: 36),
                error: (Object error, StackTrace stack) => Center(
                  child: Text(AppErrors.message(error), style: theme.textTheme.bodySmall),
                ),
                data: (List<MarketCategory> list) => ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    _CategoryChip(
                      label: 'الكل',
                      icon: Icons.apps_rounded,
                      selected: selectedCategory == null,
                      onTap: () {
                        ref.read(selectedMarketCategoryProvider.notifier).state = null;
                        setState(() => _expandedCategory = null);
                      },
                    ),
                    ...list.map(
                      (MarketCategory category) => _CategoryChip(
                        label: category.name,
                        icon: _iconFor(category.icon),
                        selected: selectedCategory == category.id,
                        onTap: () {
                          ref.read(selectedMarketCategoryProvider.notifier).state =
                              selectedCategory == category.id ? null : category.id;
                          setState(() => _expandedCategory = null);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AppSpacing.h12,
            if (catalogue.isLoading)
              const SkeletonList(itemCount: 3, height: 170)
            else if (catalogue.hasError)
              // A failed read used to fall through to «لا توجد منتجات مطابقة»,
              // which reads as an empty shop instead of an offline one.
              ErrorState(
                message: AppErrors.message(catalogue.error!),
                onRetry: () => ref.invalidate(marketCatalogueProvider),
              )
            else if (visible.isEmpty)
              StateViews.empty(
                title: 'لا توجد منتجات مطابقة',
                message: 'جرّب كلمة بحث أخرى أو اختر قسمًا مختلفًا.',
                icon: Icons.search_off_rounded,
                actionLabel: 'مسح البحث',
                onAction: () {
                  _search.clear();
                  ref.read(marketSearchProvider.notifier).state = '';
                  ref.read(selectedMarketCategoryProvider.notifier).state = null;
                },
              )
            else
              ..._buildSections(
                context,
                categories.valueOrNull ?? const <MarketCategory>[],
                grouped,
                visible,
                zone,
                fee: fee,
                outside: outside,
                quote: quote,
              ),
          ],
        ),
      ),
      bottomSheet: cart.isEmpty ? null : _CartBar(cart: cart, onViewCart: () => _openCart(zone, fee: fee, outside: outside, quote: quote)),
    );
  }

  List<Widget> _buildSections(
    BuildContext context,
    List<MarketCategory> categories,
    Map<String, List<MarketProduct>> grouped,
    List<MarketProduct> visible,
    MarketZone zone, {
    required double fee,
    required bool outside,
    required DeliveryQuote? quote,
  }) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> widgets = <Widget>[];
    final bool searching = ref.watch(marketSearchProvider).isNotEmpty;

    for (final MarketCategory category in categories) {
      final List<MarketProduct> products = grouped[category.id] ?? const <MarketProduct>[];
      if (products.isEmpty) continue;
      final bool expanded = _expandedCategory == category.id || searching;
      final List<MarketProduct> shown = expanded ? products : products.take(6).toList();

      widgets.add(
        SectionHeader(
          title: category.name,
          subtitle: '${products.length} صنف متاح',
          actionLabel: expanded ? 'عرض أقل' : 'عرض الكل',
          onAction: () => setState(
            () => _expandedCategory = expanded ? null : category.id,
          ),
        ),
      );
      widgets.add(
        SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            itemCount: shown.length,
            separatorBuilder: (_, __) => AppSpacing.w8,
            itemBuilder: (BuildContext context, int index) => SizedBox(
              width: 148,
              child: ProductCard(
                product: shown[index],
                qty: ref.watch(cartProvider).qtyOf(shown[index].id),
                onAdd: () => _add(shown[index]),
              ),
            ),
          ),
        ),
      );
      widgets.add(AppSpacing.h12);
    }

    if (widgets.isEmpty) {
      widgets.add(
        const EmptyView(
          title: 'لا توجد منتجات في هذا القسم',
          message: 'الأقسام بتتحدث باستمرار. جرّب قسم آخر.',
          icon: Icons.inventory_2_outlined,
        ),
      );
    }

    widgets.add(
      Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Text(
          outside
              ? context.l10n.t('marketOutsideFooter', <String, Object?>{
                  'fee': fee.fmt(2),
                  'km': quote?.distanceKm?.fmt(2) ?? '',
                  'min': zone.minOrder.fmt(0),
                })
              : context.l10n.t('marketInsideFooter', <String, Object?>{
                  'zone': zone.name,
                  'fee': fee.fmt(0),
                  'min': zone.minOrder.fmt(0),
                }),
          style: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
        ),
      ),
    );
    return widgets;
  }

  IconData _iconFor(String icon) => switch (icon) {
        'eco' => Icons.eco_rounded,
        'nutrition' => Icons.eco_rounded,
        'set_meal' => Icons.set_meal_rounded,
        'egg' => Icons.egg_rounded,
        _ => Icons.shopping_basket_rounded,
      };
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
      child: InkWell(
        borderRadius: AppRadius.pillAll,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.s8),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Theme.of(context).colorScheme.surface,
            borderRadius: AppRadius.pillAll,
            border: Border.all(
              color: selected ? AppColors.primary : Theme.of(context).dividerColor,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : AppColors.primaryDark,
              ),
              AppSpacing.w6,
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: selected ? Colors.white : null,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.cart, required this.onViewCart});

  final MarketCart cart;
  final VoidCallback onViewCart;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        boxShadow: AppShadow.bottomBar,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.md),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpacing.s8),
              decoration: BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
              child: Icon(Icons.shopping_bag_rounded, color: AppColors.primaryDark),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('${cart.count} صنف في السلة', style: theme.textTheme.titleSmall),
                  Text(
                    'الإجمالي ${cart.subtotal.fmt(0)} ج.م + توصيل',
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: onViewCart,
              style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
              child: const Text('عرض السلة'),
            ),
          ],
        ),
      ),
    );
  }
}
