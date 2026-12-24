import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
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

/// The expiry sweep closes a ride as `cancelled` with `cancel_reason =
/// 'no_captain'`. The card must not print «ملغي» for it: that word says the
/// rider cancelled, and nobody accepted his request.
void main() {
  setUpAll(() async => initializeDateFormatting('ar'));

  RideRequest ride(String status, String? reason) => RideRequest.fromMap(<String, dynamic>{
        'id': 'r1',
        'rider_id': 'u1',
        'service_type_id': 's1',
        'pickup_lat': 30.05,
        'pickup_lng': 31.23,
        'pickup_address': 'المعادي، شارع ٩',
        'drop_lat': 30.06,
        'drop_lng': 31.24,
        'drop_address': 'مدينة نصر، القاهرة',
        'status': status,
        'cancel_reason': reason,
        'suggested_price': 68,
        'distance_km': 8.4,
      });

  Widget host(RideRequest request) {
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => const DeliveriesScreen()),
      ],
    );
    return ProviderScope(
      overrides: <Override>[
        myRequestsProvider.overrideWith((Ref ref) => Stream<List<RideRequest>>.value(<RideRequest>[request])),
        groceryOrdersProvider.overrideWith((Ref ref) async => const <GroceryOrder>[]),
        mySentShipmentsProvider.overrideWith((Ref ref) => Stream<List<Shipment>>.value(const <Shipment>[])),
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

  testWidgets('a ride nobody accepted says the window expired, not «ملغي»', (tester) async {
    await tester.pumpWidget(host(ride('cancelled', 'no_captain')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.textContaining('المنتهية'));
    await tester.pumpAndSettle();
    expect(find.text('انتهت مدة الطلب'), findsOneWidget);
    expect(find.text('ملغي'), findsNothing);
  });

  testWidgets('a ride the rider cancelled still says «ملغي»', (tester) async {
    await tester.pumpWidget(host(ride('cancelled', 'rider')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.textContaining('المنتهية'));
    await tester.pumpAndSettle();
    expect(find.text('ملغي'), findsOneWidget);
    expect(find.text('انتهت مدة الطلب'), findsNothing);
  });
}
