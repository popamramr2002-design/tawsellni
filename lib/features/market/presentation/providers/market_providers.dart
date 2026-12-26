import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/app_providers.dart';
import '../../domain/entities/market_models.dart';

final FutureProvider<List<MarketCategory>> marketCategoriesProvider =
    FutureProvider<List<MarketCategory>>((ref) => ref.watch(marketRepositoryProvider).categories());

/// Raw catalogue (every active product) — filtered locally for instant search.
final FutureProvider<List<MarketProduct>> marketCatalogueProvider =
    FutureProvider<List<MarketProduct>>((ref) async {
  final List<MarketProduct> products = await ref.watch(marketRepositoryProvider).products();
  final List<MarketCategory> categories = await ref.watch(marketCategoriesProvider.future);
  final Map<String, String> names = <String, String>{
    for (final MarketCategory c in categories) c.id: c.name,
  };
  return products
      .map((MarketProduct p) => p.categoryName.isEmpty
          ? MarketProduct(
              id: p.id,
              categoryId: p.categoryId,
              name: p.name,
              price: p.price,
              imageUrl: p.imageUrl,
              unit: p.unit,
              discount: p.discount,
              stock: p.stock,
              active: p.active,
              categoryName: names[p.categoryId] ?? '',
            )
          : p)
      .toList();
});

/// Selected category chip: null = "الكل".
final StateProvider<String?> selectedMarketCategoryProvider = StateProvider<String?>((ref) => null);

final StateProvider<String> marketSearchProvider = StateProvider<String>((ref) => '');

final Provider<List<MarketProduct>> visibleMarketProductsProvider =
    Provider<List<MarketProduct>>((ref) {
  final List<MarketProduct> all = ref.watch(marketCatalogueProvider).valueOrNull ?? const <MarketProduct>[];
  final String? category = ref.watch(selectedMarketCategoryProvider);
  final String query = ref.watch(marketSearchProvider).trim();
  return all.where((MarketProduct p) {
    final bool inCategory = category == null || p.categoryId == category;
    final bool matches =
        query.isEmpty || p.name.contains(query) || p.categoryName.contains(query);
    return inCategory && matches;
  }).toList();
});

final Provider<Map<String, List<MarketProduct>>> productsByCategoryProvider =
    Provider<Map<String, List<MarketProduct>>>((ref) {
  final List<MarketProduct> products = ref.watch(visibleMarketProductsProvider);
  final Map<String, List<MarketProduct>> grouped = <String, List<MarketProduct>>{};
  for (final MarketProduct product in products) {
    grouped.putIfAbsent(product.categoryId, () => <MarketProduct>[]).add(product);
  }
  return grouped;
});

final StateNotifierProvider<CartController, MarketCart> cartProvider =
    StateNotifierProvider<CartController, MarketCart>((ref) => CartController());

class CartController extends StateNotifier<MarketCart> {
  CartController() : super(const MarketCart());

  void add(MarketProduct product, {int qty = 1}) => state = state.add(product, qty: qty);

  void increment(String productId) {
    final int current = state.qtyOf(productId);
    state = state.setQty(productId, current + 1);
  }

  void decrement(String productId) {
    final int current = state.qtyOf(productId);
    state = state.setQty(productId, current - 1);
  }

  void remove(String productId) => state = state.remove(productId);

  void clear() => state = state.clear();
}

/// The customer's own «محلك» orders, newest first. The repository has had
/// `myOrders()` since the market shipped; nothing rendered it until the receipt
/// needed a door.
final FutureProvider<List<MarketOrder>> marketOrdersProvider =
    FutureProvider<List<MarketOrder>>(
  (ref) => ref.watch(marketRepositoryProvider).myOrders(),
);
