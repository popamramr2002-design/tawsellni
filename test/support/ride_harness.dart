import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';
import 'package:tawsellni/features/vehicles/presentation/providers/vehicle_type_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/services/location_service.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rides/data/demo_ride_repository.dart';
import 'package:tawsellni/features/rides/data/ride_repository.dart';
import 'package:tawsellni/features/rides/domain/entities/ride_models.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';

/// A demo repository that never advances on timers, so a test decides every
/// transition itself.
DemoRideRepository demoRideRepository() => DemoRideRepository(autoAdvance: false);

/// Container with the four Step 6 overrides every screen test needs: the
/// in-memory repository, no map tiles (a tile request can only fail in a test),
/// and no peak surge so fares are deterministic.
ProviderContainer rideContainer({
  RideRepository? repository,
  double surge = 0,
  bool tiles = false,
  bool realtime = true,
  LocationService? locationService,
  List<ServiceVehicleType>? insideCityOffers,
  List<Override> extraOverrides = const <Override>[],
}) {
  FeatureFlags.setRealtimeEnabled(realtime);
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      rideRepositoryProvider.overrideWithValue(repository ?? demoRideRepository()),
      mapTilesEnabledProvider.overrideWithValue(tiles),
      surgeRateProvider.overrideWithValue(surge),
      if (locationService != null)
        locationServiceProvider.overrideWithValue(locationService),
      // The classes a zone offers are the panel's rows. In a test the panel is
      // this fixture: the same six rows production has for «داخل المدينة» and
      // the two the city fleet shares with «خارج المدينة».
      for (final String scope in <String>['inside_city', 'intercity'])
        serviceVehicleTypesProvider(scope).overrideWith((Ref ref) async =>
            scope == 'inside_city' && insideCityOffers != null
                ? insideCityOffers
                : panelOffers(scope)),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Plain `MaterialApp` in RTL, with a tall surface so a full screen never
/// overflows during a test.
Widget rideApp(Widget child, ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

/// Router-backed app: the screen under test sits at `/`, and the three
/// destinations the screens navigate to answer with a marker text instead of
/// building the real screen (so no navigation test recurses).
Widget rideRouterApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/home',
        builder: (_, __) => const Scaffold(body: Text('home-marker')),
      ),
      GoRoute(
        path: '/ride/tracking/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('tracking-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/ride/chat/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('chat-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/ride/rating/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('rating-marker-${state.pathParameters['id']}')),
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

/// A place inside Maadi (القاهرة) — one neighbourhood, so the tier is `intra`.
RidePlace maadi({String label = 'المعادي، القاهرة'}) => RidePlace(
      label: label,
      lat: 29.9603,
      lng: 31.2569,
      governorateId: 'g-cairo',
      governorateName: 'القاهرة',
      neighborhoodId: 'n-maadi',
    );

/// Dokki (الجيزة): same-country, different governorate → `travel`.
RidePlace dokki({String label = 'الدقي، الجيزة'}) => RidePlace(
      label: label,
      lat: 30.0382,
      lng: 31.2118,
      governorateId: 'g-giza',
      governorateName: 'الجيزة',
      neighborhoodId: 'n-dokki',
    );

/// Nasr City: same governorate, different neighbourhood → `inter`.
RidePlace nasrCity({String label = 'مدينة نصر، القاهرة'}) => RidePlace(
      label: label,
      lat: 30.0511,
      lng: 31.3437,
      governorateId: 'g-cairo',
      governorateName: 'القاهرة',
      neighborhoodId: 'n-nasr',
    );

/// Creates a demo ride (optionally with a captain assigned) and returns its id.
Future<String> seedDemoRide(
  DemoRideRepository repository, {
  bool accept = true,
  bool complete = false,
}) async {
  final Ride ride = await repository.requestRide(
    RideBookingDraft(
      from: maadi(),
      to: nasrCity(),
      vehicleKey: 'private',
      vehicleLabel: 'ملاكي',
      paymentMethod: 'cash',
      quote: const RideQuote(
        base: 56,
        surgeAmount: 0,
        tierMultiplier: 1.4,
        serviceFee: 3,
        total: 82,
        distanceKm: 6.6,
      ),
    ),
  );
  if (accept) repository.assignCaptain(ride.id);
  if (complete) {
    repository.advance(ride.id);
    repository.advance(ride.id);
    repository.advance(ride.id);
  }
  return ride.id;
}

void useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}


/// The booking screen is three steps: trip → vehicle → summary. A test that
/// looks at the vehicle list, the tier badge or the price has to get past the
/// first step, and a test that submits has to pass all three.
Future<void> advanceBookingStep(WidgetTester tester, {int times = 1}) async {
  for (int i = 0; i < times; i++) {
    await tester.tap(find.byKey(const ValueKey<String>('ride-cta')));
    await tester.pumpAndSettle();
  }
}

/// The panel's rows for a scope, as a test fixture. Production reads these from
/// `service_vehicle_types`; nothing here is used by the app.
List<ServiceVehicleType> panelOffers(String scope) {
  VehicleType type(String key, String name) => VehicleType(
        key: key,
        nameAr: name,
        nameEn: key,
        icon: '',
        descriptionAr: '$name داخل المدينة',
        maxWeightKg: null,
        active: true,
        sortOrder: 0,
        legacyKey: '',
      );
  ServiceVehicleType offer(String key, String name, double base, double perKm,
          int order) =>
      ServiceVehicleType(
        serviceTypeId: scope,
        vehicleType: type(key, name),
        baseFare: base,
        perKm: perKm,
        minFare: 0,
        sortOrder: order,
        active: true,
      );
  if (scope == 'intercity') {
    return <ServiceVehicleType>[
      offer('private', 'ملاكي', 12, 6.5, 1),
      offer('van', 'فان', 18, 9, 2),
      offer('bus', 'أتوبيس', 30, 4.5, 3),
    ];
  }
  return <ServiceVehicleType>[
    offer('quarter_ton', 'ربع نقل', 20, 9, 1),
    offer('half_ton', 'نصف نقل', 30, 12, 2),
    offer('scooter', 'موتوسيكل', 7, 4, 3),
    offer('tricycle', 'تروسيكل', 8, 4.5, 4),
    offer('private', 'ملاكي', 12, 6.5, 5),
    offer('van', 'فان', 18, 9, 6),
  ];
}

/// One panel row, priced or not. `base` null means the admin has not set a fare
/// for this class in this zone.
ServiceVehicleType panelOffer(
  String key,
  String name, {
  double? base,
  double? perKm,
  double? minFare,
  int order = 1,
}) =>
    ServiceVehicleType(
      serviceTypeId: 'inside_city',
      vehicleType: VehicleType(
        key: key,
        nameAr: name,
        nameEn: key,
        icon: '',
        descriptionAr: '',
        maxWeightKg: null,
        active: true,
        sortOrder: order,
        legacyKey: '',
      ),
      baseFare: base,
      perKm: perKm,
      minFare: minFare,
      sortOrder: order,
      active: true,
    );
