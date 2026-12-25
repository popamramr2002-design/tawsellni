// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/presentation/deliveries_screen.dart';
import 'package:tawsellni/features/rider_orders/presentation/providers/order_providers.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

import 'golden_harness.dart';

/// The ride card, not the screen that holds it.
///
/// This baseline used to photograph `DeliveriesScreen` whole, so every section
/// added to «طلباتي» — a parcels block, a grocery tab — re-cut it and hid a real
/// regression behind a known-false red. The card is what has a fixed shape; the
/// list around it is expected to grow.
void main() {
  setUpAll(() async {
    loadGoldenFonts();
    await initializeDateFormatting('ar');
  });

  testWidgets('ride card - default (light, RTL)', (tester) async {
    useGoldenScreen(tester);
    // This one baseline cannot be repainted here. It is the app's one
    // local-SDK-drifted golden: its committed image is what CI renders, and a
    // local render is 0.23% away, so regenerating it on this machine turns CI
    // red. The shadow flag changes this card by 5.63%, so it cannot keep the old
    // renderer either unless it is exempted here. It is, and it is the only one.
    debugDisableShadows = true;
    final RideRequest ride = RideRequest.fromMap(<String, dynamic>{
      'id': 'r1',
      'rider_id': 'u1',
      'service_type_id': 's1',
      'pickup_lat': 30.05,
      'pickup_lng': 31.23,
      'pickup_address': 'المعادي، شارع ٩',
      'drop_lat': 30.06,
      'drop_lng': 31.24,
      'drop_address': 'مدينة نصر، القاهرة',
      'status': 'searching',
      'suggested_price': 68,
      'distance_km': 8.4,
      // A fixed instant: the card prints the creation date, and a fixture that
      // defaults to now() re-cuts the golden every minute.
      'created_at': '2026-12-20T09:15:00Z',
    });
    final ProviderContainer container = ProviderContainer(overrides: <Override>[
      myRequestsProvider.overrideWith(
          (Ref ref) => Stream<List<RideRequest>>.value(<RideRequest>[ride])),
      groceryOrdersProvider
          .overrideWith((Ref ref) async => const <GroceryOrder>[]),
      mySentShipmentsProvider.overrideWith(
          (Ref ref) => Stream<List<Shipment>>.value(const <Shipment>[])),
    ]);
    addTearDown(container.dispose);
    await tester
        .pumpWidget(goldenApp(const DeliveriesScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byKey(const ValueKey<String>('order-ride-card-r1')),
      matchesGoldenFile('baselines/ride_card_default.png'),
    );
  });
}
