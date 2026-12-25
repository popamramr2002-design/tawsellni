@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/market/data/delivery_quote.dart';
import 'package:tawsellni/features/market/data/market_zones.dart';
import 'package:tawsellni/features/market/domain/entities/market_models.dart';
import 'package:tawsellni/features/market/presentation/cart_sheet.dart';
import 'package:tawsellni/core/widgets/buttons.dart';
import 'package:tawsellni/features/grocery/domain/entities/product_model.dart';
import 'package:tawsellni/features/grocery/presentation/cart_screen.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';
import 'package:tawsellni/features/market/presentation/providers/market_providers.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart'
    show GeoPoint;

import '../support/grocery_harness.dart';
import 'golden_harness.dart';

/// The cart outside every طازة region: the fee the server returned, the
/// distance and the minutes that explain it, and the refusal past the ceiling.
///
/// These are the strings that changed when the boundary moved, and they are the
/// ones most likely to clip: a parenthesised distance and minutes in Arabic, and
/// a sentence carrying two numbers.
void main() {
  setUpAll(loadGoldenFonts);

  const MarketProduct tomato = MarketProduct(
    id: 'gp-tomato',
    categoryId: 'veg',
    name: 'طماطم بلدي',
    price: 25,
    unit: 'كيلو',
    stock: 20,
  );

  Future<void> pumpSheet(
    WidgetTester tester,
    ProviderContainer container,
    CartSheet sheet,
  ) async {
    await tester.pumpWidget(
      groceryRouterApp(Scaffold(body: sheet), container),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('market cart — outside every region',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer();
    container.read(cartProvider.notifier).add(tomato);
    container.read(cartProvider.notifier).add(tomato);
    // Far south of المعادي: outside every region's radius.
    final MarketZone zone = MarketZones.nearest(
      const GeoPoint(lat: 29.8500, lng: 31.3300, address: 'خارج النطاق'),
    )!;
    await pumpSheet(
      tester,
      container,
      CartSheet(
        zone: zone,
        fee: 41.75,
        outsideRegion: true,
        quote: const DeliveryQuote(
          pricedBy: 'distance',
          fee: 41.75,
          distanceKm: 4.95,
          minutes: 14,
          maxKm: 15,
        ),
      ),
    );
    await expectLater(
      find.byType(CartSheet),
      matchesGoldenFile('baselines/market_cart_outside_region.png'),
    );
  });

  testWidgets('market cart — past the ceiling', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer();
    container.read(cartProvider.notifier).add(tomato);
    // Far south of المعادي: outside every region's radius.
    final MarketZone zone = MarketZones.nearest(
      const GeoPoint(lat: 29.8500, lng: 31.3300, address: 'خارج النطاق'),
    )!;
    await pumpSheet(
      tester,
      container,
      CartSheet(
        zone: zone,
        fee: 183.40,
        outsideRegion: true,
        quote: const DeliveryQuote(
          pricedBy: 'distance',
          fee: 183.40,
          distanceKm: 27.28,
          minutes: 74,
          maxKm: 15,
          beyondMax: true,
        ),
      ),
    );
    await expectLater(
      find.byType(CartSheet),
      matchesGoldenFile('baselines/market_cart_beyond_max.png'),
    );
  });

  testWidgets('grocery cart — the delivery could not be priced',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer(
      extraOverrides: <Override>[
        // The server could not answer: the cart must say so, not present the
        // region's fee as the price.
        deliveryQuoteProvider.overrideWith(
          (Ref ref) async => throw StateError('no quote'),
        ),
      ],
    );
    container.read(groceryCartProvider.notifier).add(
          GroceryProduct(
            id: tomatoId,
            categoryId: 'veg',
            name: 'طماطم بلدي',
            price: 25,
            unit: 'كيلو',
            stock: 20,
          ),
        );
    await tester.pumpWidget(groceryRouterApp(const CartScreen(), container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(CartScreen),
      matchesGoldenFile('baselines/grocery_cart_pricing_failed.png'),
    );
  });

  testWidgets('grocery cart — past the delivery ceiling',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = groceryContainer(
      extraOverrides: <Override>[
        deliveryQuoteProvider.overrideWith(
          (Ref ref) async => const DeliveryQuote(
            pricedBy: 'distance',
            fee: 183.40,
            distanceKm: 27.28,
            minutes: 74,
            maxKm: 15,
            beyondMax: true,
          ),
        ),
      ],
    );
    container.read(groceryCartProvider.notifier).add(
          GroceryProduct(
            id: tomatoId,
            categoryId: 'veg',
            name: 'طماطم بلدي',
            price: 25,
            unit: 'كيلو',
            stock: 20,
          ),
        );
    await tester.pumpWidget(groceryRouterApp(const CartScreen(), container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The refusal must be visible and the button must be dead.
    expect(find.byKey(const ValueKey<String>('cart-beyond-max')).hitTestable(),
        findsOneWidget);
    // A disabled button that still looks pressable is the same fault as a
    // wrong number: assert the control itself, not only the message.
    final PrimaryButton checkout = tester.widget<PrimaryButton>(
        find.byKey(const ValueKey<String>('cart-checkout')));
    expect(checkout.onPressed, isNull,
        reason: 'checkout must be dead past the ceiling');
    await expectLater(
      find.byType(CartScreen),
      matchesGoldenFile('baselines/grocery_cart_beyond_max.png'),
    );
  });
}
