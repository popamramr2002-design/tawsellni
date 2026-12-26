import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/grocery/domain/entities/grocery_order_model.dart';
import 'package:tawsellni/features/grocery/providers/grocery_providers.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/presentation/deliveries_screen.dart';
import 'package:tawsellni/features/rider_orders/presentation/providers/order_providers.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';

/// «طلباتي» is every order the person placed, and the kind is written on the
/// card. A parcel he booked was invisible here because the only shipments
/// provider filters `carrier_id = me` — the courier's list, not the sender's.
void main() {
  Widget host(List<Shipment> sent) {
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const DeliveriesScreen()),
        GoRoute(path: '/ship/tracking/:id', builder: (_, __) => const Scaffold(body: Text('tracking'))),
      ],
    );
    return ProviderScope(
      overrides: <Override>[
        myRequestsProvider.overrideWith((Ref ref) => Stream<List<RideRequest>>.value(const <RideRequest>[])),
        groceryOrdersProvider.overrideWith((Ref ref) async => const <GroceryOrder>[]),
        mySentShipmentsProvider.overrideWith((Ref ref) => Stream<List<Shipment>>.value(sent)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        routerConfig: router,
      ),
    );
  }

  testWidgets('a parcel the customer sent appears in his own orders', (WidgetTester tester) async {
    await tester.pumpWidget(host(<Shipment>[
      Shipment(
        id: 'shp-1',
        status: ShipmentStatus.pending,
        price: 71,
        createdAt: DateTime(2026, 12, 24, 22),
      ),
    ]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Parcels have their own screen now: «طلباتي» holds orders, «شحناتي» holds
    // what he sent.
    await tester.tap(find.textContaining('شحناتي'));
    await tester.pumpAndSettle();

    // The kind is on the card, and the state is the shipment's own wording.
    expect(find.text('شحنة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('order-shipment-status-shp-1')), findsOneWidget);
    expect(find.text('بانتظار الناقل'), findsOneWidget);
    // And the cancel is reachable from the card, which is the path he described.
    expect(find.byKey(const ValueKey<String>('order-shipment-cancel-shp-1')), findsOneWidget);
  });

  testWidgets('a parcel cancelled before a courier took it leaves his list', (WidgetTester tester) async {
    await tester.pumpWidget(host(<Shipment>[
      Shipment(
        id: 'shp-never-taken',
        status: ShipmentStatus.cancelled,
        price: 71,
        createdAt: DateTime(2026, 12, 24, 22),
      ),
      Shipment(
        id: 'shp-taken',
        status: ShipmentStatus.cancelled,
        price: 55,
        carrierId: 'courier-1',
        createdAt: DateTime(2026, 12, 23, 20),
      ),
    ]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.textContaining('شحناتي'));
    await tester.pumpAndSettle();

    // Nobody took it: no captain, no money, no journey — nothing to look back at.
    expect(find.byKey(const ValueKey<String>('order-shipment-status-shp-never-taken')), findsNothing);
    // A courier carried it, so it is a record and it stays.
    expect(find.byKey(const ValueKey<String>('order-shipment-status-shp-taken')), findsOneWidget);
  });
}
