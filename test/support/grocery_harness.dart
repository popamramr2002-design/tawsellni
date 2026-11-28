import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/grocery/data/cart_storage.dart';
import 'package:tawsellni/features/grocery/data/demo_grocery_repository.dart';
import 'package:tawsellni/features/grocery/data/grocery_repository.dart';
import 'package:tawsellni/features/grocery/domain/entities/coupon_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';

/// Ids of two seeded demo products.
const String tomatoId = 'gp-tomato';
const String milkId = 'gp-milk';

/// Demo repository whose selected calls fail, to exercise error states.
class FailingGroceryRepository extends DemoGroceryRepository {
  FailingGroceryRepository({
    this.failCategories = false,
    this.failProducts = false,
    this.failProduct = false,
    this.failOrder = false,
  });

  final bool failCategories;
  final bool failProducts;
  final bool failProduct;
  final bool failOrder;

  @override
  Future<List<GroceryCategory>> categories() => failCategories
      ? Future<List<GroceryCategory>>.error(const GroceryException('offline'))
      : super.categories();

  @override
  Future<List<GroceryProduct>> products({String? categoryId}) => failProducts
      ? Future<List<GroceryProduct>>.error(const GroceryException('offline'))
      : super.products(categoryId: categoryId);

  @override
  Future<GroceryProduct?> productById(String id) => failProduct
      ? Future<GroceryProduct?>.error(const GroceryException('offline'))
      : super.productById(id);

  @override
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft) => failOrder
      ? Future<GroceryOrder>.error(const GroceryException('تعذّر إنشاء الطلب.'))
      : super.placeOrder(draft);
}

/// Repository that returns a fixed catalogue (for empty/unavailable cases).
class FixedGroceryRepository extends DemoGroceryRepository {
  FixedGroceryRepository({this.catalogue = const <GroceryProduct>[]});

  final List<GroceryProduct> catalogue;

  @override
  Future<List<GroceryProduct>> products({String? categoryId}) async => catalogue;

  @override
  Future<List<GroceryProduct>> search(String query) async => catalogue;

  @override
  Future<GroceryProduct?> productById(String id) async {
    for (final GroceryProduct product in catalogue) {
      if (product.id == id) return product;
    }
    return null;
  }
}

/// Records the draft handed to `placeOrder`, so the screen test can assert on
/// exactly what checkout sent.
class RecordingGroceryRepository extends DemoGroceryRepository {
  final List<GroceryOrderDraft> drafts = <GroceryOrderDraft>[];

  @override
  Future<GroceryOrder> placeOrder(GroceryOrderDraft draft) {
    drafts.add(draft);
    return super.placeOrder(draft);
  }
}

/// Container with the demo repository, an in-memory cart storage and no search
/// debounce (tests must not depend on wall-clock time).
ProviderContainer groceryContainer({
  GroceryRepository? repository,
  CartStorage? storage,
  Duration debounce = Duration.zero,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      groceryRepositoryProvider.overrideWithValue(repository ?? DemoGroceryRepository()),
      cartStorageProvider.overrideWithValue(storage ?? MemoryCartStorage()),
      groceryDebounceProvider.overrideWithValue(debounce),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Tall surface so lists, grids and the sticky CTA are all laid out — the app's
/// own screens assume a phone viewport, not the 800×600 test default.
void useTallScreen(WidgetTester tester, {double height = 1600}) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget groceryApp(Widget child, ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

/// Router-backed app with a marker for each destination the screens can push.
Widget groceryRouterApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/grocery',
        builder: (_, __) => const Scaffold(body: Text('grocery-marker')),
      ),
      GoRoute(
        path: '/grocery/product/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('product-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/cart',
        builder: (_, __) => const Scaffold(body: Text('cart-marker')),
      ),
      GoRoute(
        path: '/checkout',
        builder: (_, __) => const Scaffold(body: Text('checkout-marker')),
      ),
      // The order now lands on its tracking screen, so the marker for it has to
      // exist here too.
      GoRoute(
        path: '/grocery/order/:id',
        builder: (_, __) => const Scaffold(body: Text('order-marker')),
      ),
      GoRoute(
        path: '/deliveries',
        builder: (_, __) => const Scaffold(body: Text('deliveries-marker')),
      ),
    ],
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: router,
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

/// A coupon that mirrors the seeded `TAWSEL10`.
const Coupon tawselCoupon = Coupon(code: 'TAWSEL10', percentOff: 10, minSubtotal: 100);
