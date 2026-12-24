import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';
import 'package:tawsellni/features/vehicles/presentation/providers/vehicle_type_providers.dart';
import 'package:tawsellni/features/wallet/data/payment_settings_repository.dart';
import 'package:tawsellni/features/wallet/presentation/widgets/payment_method_selector.dart';

export 'ride_harness.dart' show dokki, maadi, nasrCity, useTallScreen;

/// Ids of the two seeded demo shipments.
const String intraShipmentId = 'demo-ship-intra-1';
const String interShipmentId = 'demo-ship-inter-1';

/// Same neighbourhood as [maadi] — the tier detector returns `intra`.
RidePlace maadiStreet({String label = 'شارع 9، المعادي'}) => RidePlace(
      label: label,
      lat: 29.9580,
      lng: 31.2600,
      governorateId: 'g-cairo',
      governorateName: 'القاهرة',
      neighborhoodId: 'n-maadi',
    );

/// Two governorates, enough for the booking form's gate to open.
const List<Governorate> shipGovernorates = <Governorate>[
  Governorate(id: 'g-cairo', name: 'القاهرة', code: 'CAI', lat: 30.0444, lng: 31.2357),
  Governorate(id: 'g-giza', name: 'الجيزة', code: 'GIZ', lat: 30.0131, lng: 31.2089),
];

/// How [shipContainer] should answer `governoratesProvider`.
enum ShipGovernorates { data, empty, loading, error }

/// Container with the Step 7 overrides: the in-memory repository, no map tiles,
/// and a deterministic governorate list for the form's gate.
/// The catalogue the booking tests run on: the same four freight vehicles and
/// two delivery vehicles the old in-code catalogue carried, now as rows.
const List<VehicleType> _testVehicleTypes = <VehicleType>[
  VehicleType(key: 'car', nameAr: 'سيارة', icon: 'directions_car_rounded', maxWeightKg: 100, sortOrder: 10),
  VehicleType(key: 'motorcycle', nameAr: 'موتوسيكل', icon: 'two_wheeler_rounded', maxWeightKg: 20, sortOrder: 20),
  VehicleType(key: 'quarter_ton', nameAr: 'ربع نقل', icon: 'local_shipping_rounded', maxWeightKg: 250, sortOrder: 30),
  VehicleType(key: 'half_ton', nameAr: 'نصف نقل', icon: 'local_shipping_rounded', maxWeightKg: 500, sortOrder: 40),
  VehicleType(key: 'truck', nameAr: 'نقل', icon: 'local_shipping_rounded', maxWeightKg: 5000, sortOrder: 50),
];

ServiceVehicleType _offer(String code, String key, double baseFare, double perKm) {
  final VehicleType type = _testVehicleTypes.firstWhere((VehicleType t) => t.key == key);
  return ServiceVehicleType(
    serviceTypeId: code,
    vehicleType: type,
    baseFare: baseFare,
    perKm: perKm,
  );
}

final Map<String, List<ServiceVehicleType>> _testOffers = <String, List<ServiceVehicleType>>{
  'freight': <ServiceVehicleType>[
    _offer('freight', 'car', 20, 6),
    _offer('freight', 'quarter_ton', 30, 8),
    _offer('freight', 'half_ton', 45, 11),
    _offer('freight', 'truck', 80, 16),
  ],
  'inside_city': <ServiceVehicleType>[
    _offer('inside_city', 'motorcycle', 10, 4),
    _offer('inside_city', 'car', 20, 6),
  ],
};

ProviderContainer shipContainer({
  ShipmentRepository? repository,
  bool tiles = false,
  ShipGovernorates governorates = ShipGovernorates.data,
  PaymentMethodsSnapshot? paymentMethods,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      shipmentRepositoryProvider.overrideWithValue(repository ?? DemoShipmentRepository()),
      mapTilesEnabledProvider.overrideWithValue(tiles),
      governoratesProvider.overrideWith((Ref ref) => _governorates(governorates)),
      // Synchronous on purpose: a `FutureProvider` that returns its value
      // directly is `AsyncData` on the first read, so a test that asks for a
      // quote straight after choosing a vehicle gets one instead of a null.
      vehicleTypeCatalogueProvider.overrideWith((Ref ref) => _testVehicleTypes),
      serviceVehicleTypesProvider.overrideWith(
        (Ref ref, String code) => _testOffers[code] ?? const <ServiceVehicleType>[],
      ),
      if (paymentMethods != null)
        paymentMethodsProvider.overrideWith((Ref ref) async => paymentMethods),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// The form does not preselect a vehicle — a parcel is booked for the one the
/// customer picks — so a test that needs a price chooses one first.
void chooseShipVehicle(ProviderContainer container, {String key = 'car'}) {
  container.read(shipBookingProvider.notifier).selectVehicle(key);
}

FutureOr<List<Governorate>> _governorates(ShipGovernorates mode) {
  switch (mode) {
    case ShipGovernorates.data:
      return shipGovernorates;
    case ShipGovernorates.empty:
      return const <Governorate>[];
    case ShipGovernorates.error:
      return Future<List<Governorate>>.error(StateError('offline'));
    case ShipGovernorates.loading:
      // Never completes: keeps the screen in its loading state.
      return Completer<List<Governorate>>().future;
  }
}

/// Plain `MaterialApp` in RTL over a tall surface.
Widget shipApp(Widget child, ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

/// Router-backed app: the screen under test at `/`, markers for the two
/// destinations it can push (`/ship/tracking/:id` and `/support`).
Widget shipRouterApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/ship/tracking/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('ship-tracking-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/support',
        builder: (_, __) => const Scaffold(body: Text('support-marker')),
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
