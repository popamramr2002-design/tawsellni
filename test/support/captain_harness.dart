import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_stats.dart';
import 'package:tawsellni/features/captain/domain/entities/pin_verification.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/rider_orders/data/orders_repository.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/wallet/data/wallet_repository.dart';
import 'package:tawsellni/features/wallet/domain/entities/manual_payment.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

const String pinnedTripId = 't-step10-pin';

CaptainRepository demoCaptainRepository() =>
    CaptainRepository(client: null, demo: true, userId: DemoStore.captainId);

DocumentsRepository demoDocumentsRepository() =>
    DocumentsRepository(client: null, demo: true, userId: DemoStore.captainId);

WalletRepository demoCaptainWallet() =>
    WalletRepository(client: null, demo: true, userId: DemoStore.captainId);

/// A trip in the demo store so the trip screen has something to render.
/// Re-seeding the same id is a no-op replacement, so tests can call it freely.
Trip seedDemoTrip({
  String id = pinnedTripId,
  TripStatus status = TripStatus.arrived,
  double price = 120,
}) {
  final DemoStore store = DemoStore.instance;
  final Trip trip = Trip(
    id: id,
    requestId: 'req-$id',
    captainId: DemoStore.captainId,
    status: status,
    finalPrice: price,
    commissionRate: 10,
    distanceKm: 8.4,
    durationMin: 22,
    acceptedAt: DateTime.now().subtract(const Duration(minutes: 9)),
    pickupAddress: 'شارع الجيش، العتبة',
    dropAddress: 'شارع عبد العزيز، وسط البلد',
    riderName: 'سلمى',
    riderPhone: '201000000002',
  );
  final int index = store.trips.indexWhere((Trip t) => t.id == id);
  if (index >= 0) {
    store.trips[index] = trip;
  } else {
    store.trips.insert(0, trip);
  }
  return trip;
}

Trip? demoStoreTrip(String id) {
  for (final Trip trip in DemoStore.instance.trips) {
    if (trip.id == id) return trip;
  }
  return null;
}

/// Captain repository that records writes and can fail on demand.
class RecordingCaptainRepository extends CaptainRepository {
  RecordingCaptainRepository({
    this.failStats = false,
    this.failPin = false,
    this.failAvailability = false,
    this.failNearby = false,
    CaptainStats? statsOverride,
  })  : _statsOverride = statsOverride,
        super(client: null, demo: true, userId: DemoStore.captainId);

  final bool failStats;
  final bool failPin;
  final bool failAvailability;
  final bool failNearby;
  final CaptainStats? _statsOverride;

  final List<PinVerification> pins = <PinVerification>[];
  final List<CaptainPeriod> periods = <CaptainPeriod>[];
  final List<bool> availabilityCalls = <bool>[];

  @override
  Future<PinVerification> verifyRidePin(
      {required String tripId, required String pin}) async {
    if (failPin) throw const AppException('تعذّر التحقق من رمز الرحلة.');
    final PinVerification result =
        await super.verifyRidePin(tripId: tripId, pin: pin);
    pins.add(result);
    return result;
  }

  @override
  Future<CaptainStats> stats(CaptainPeriod period) async {
    periods.add(period);
    if (failStats) throw const AppException('تعذّر تحميل إحصائياتك.');
    return _statsOverride ?? super.stats(period);
  }

  @override
  Future<List<RideRequest>> nearbyRequests(
          {Map<String, Set<String>>? serviceVehicles}) =>
      failNearby
          ? Future<List<RideRequest>>.error(
              const AppException('تعذّر تحميل الطلبات القريبة.'))
          : super.nearbyRequests(serviceVehicles: serviceVehicles);

  @override
  Future<void> setActive(bool active) {
    if (failAvailability)
      throw const AppException('تعذّر تحديث حالة الاستقبال.');
    availabilityCalls.add(active);
    return super.setActive(active);
  }
}

/// A vehicle that is not yet verified, so the editable branch of the vehicle
/// screen runs and `saveVehicle` can be observed.
class UnverifiedVehicleRepository extends DocumentsRepository {
  UnverifiedVehicleRepository()
      : super(client: null, demo: true, userId: DemoStore.captainId);

  final List<Map<String, dynamic>> saved = <Map<String, dynamic>>[];

  @override
  Future<VehicleInfo?> vehicle() async => const VehicleInfo(
        id: 'v-test',
        type: 'private',
        brand: 'تويوتا',
        model: 'كورولا',
        plate: 'أ ب ج 123',
        color: 'أبيض',
        year: 2021,
        verified: false,
      );

  @override
  Future<List<VehicleInfo>> vehicles() async => <VehicleInfo>[
        const VehicleInfo(
          id: 'v-test',
          type: 'private',
          brand: 'تويوتا',
          model: 'كورولا',
          plate: 'أ ب ج 123',
          color: 'أبيض',
          year: 2021,
          verified: false,
        ),
      ];

  @override
  Future<String?> saveVehicle(
    Map<String, dynamic> payload, {
    String? vehicleId,
    bool create = false,
  }) async {
    saved.add(payload);
    return 'harness-vehicle-${saved.length}';
  }
}

class FailingDocumentsRepository extends DocumentsRepository {
  FailingDocumentsRepository()
      : super(client: null, demo: true, userId: DemoStore.captainId);

  @override
  Future<VehicleInfo?> vehicle() => Future<VehicleInfo?>.error(
      const AppException('تعذّر تحميل بيانات المركبة.'));

  @override
  Future<List<VehicleInfo>> vehicles() => Future<List<VehicleInfo>>.error(
      const AppException('تعذّر تحميل بيانات المركبة.'));
}

/// Vehicle with documents in every state, for the status list.
class DocumentedVehicleRepository extends UnverifiedVehicleRepository {
  @override
  Future<List<CaptainDocument>> list() async => const <CaptainDocument>[
        CaptainDocument(
          id: 'd1',
          kind: DocumentKind.drivingLicense,
          status: DocumentStatus.approved,
        ),
        CaptainDocument(
          id: 'd2',
          kind: DocumentKind.vehicleLicense,
          side: DocumentSide.front,
          status: DocumentStatus.pending,
        ),
        CaptainDocument(
          id: 'd3',
          kind: DocumentKind.nationalId,
          side: DocumentSide.back,
          status: DocumentStatus.rejected,
          rejectReason: 'الصورة غير واضحة',
        ),
      ];
}

/// Wallet repository with fixed balance/settings, so withdrawal limits are
/// asserted against known numbers instead of the demo defaults.
class FixedWalletRepository extends WalletRepository {
  FixedWalletRepository({this.balance = 900, this.minimum = 500})
      : super(client: null, demo: true, userId: DemoStore.captainId);

  final double balance;
  final double minimum;

  @override
  Future<WalletSummary> summary() async => WalletSummary(
        balance: balance,
        monthEarnings: 420,
        monthCommission: 42,
        monthTrips: 7,
      );

  @override
  // Destinations, not just switches. `PaymentSettings.activeProviders` now
  // requires a transfer target, because a provider with an empty number paints
  // a card with nowhere to send the money — so a fixture with no numbers is a
  // panel configuration that cannot exist, and the screens correctly show
  // nothing for it.
  Future<PaymentSettings> settings() async => PaymentSettings(
        vodafoneNumber: '01000000001',
        etisalatNumber: '01100000002',
        instaPayAddress: 'captain@instapay',
        minWithdrawal: minimum,
      );

  @override
  Future<PayoutDetails?> payoutDetails() async => null;
}

class FailingWalletRepository extends WalletRepository {
  FailingWalletRepository()
      : super(client: null, demo: true, userId: DemoStore.captainId);

  @override
  Future<WalletSummary> summary() =>
      Future<WalletSummary>.error(const AppException('تعذّر تحميل المحفظة.'));
}

/// Provider scope with no Supabase and no plugins: every repository the Step 10
/// screens touch is overridden with a demo or recording one.
ProviderContainer captainContainer({
  CaptainRepository? captain,
  DocumentsRepository? documents,
  WalletRepository? wallet,
  bool demoOrders = true,
}) {
  final WalletRepository walletRepository = wallet ?? demoCaptainWallet();
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      captainRepositoryProvider
          .overrideWithValue(captain ?? demoCaptainRepository()),
      documentsRepositoryProvider
          .overrideWithValue(documents ?? demoDocumentsRepository()),
      walletRepositoryProvider.overrideWithValue(walletRepository),
      // The captain family short-circuits to its own demo repository while
      // `demoMode` is on, so it must be overridden too for the fixed numbers
      // in `FixedWalletRepository` to be the ones under test.
      walletRepositoryFamilyProvider
          .overrideWith((Ref ref, bool captain) => walletRepository),
      if (demoOrders)
        ordersRepositoryProvider.overrideWithValue(
          OrdersRepository(
              client: null, demo: true, userId: DemoStore.captainId),
        ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Tall surface so lists and sticky buttons lay out.
void useTallCaptainScreen(WidgetTester tester, {double height = 2200}) {
  // Logical 1080 × height at dpr 1, like the ride harness: wide enough that the
  // RTL status rows of the existing screens do not overflow at test time.
  tester.view.physicalSize = Size(1080, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Router-backed app with a marker for every destination the screens push to.
Widget captainRouterApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/captain/trip/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('trip-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/captain/pin/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('pin-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/captain/vehicle',
        builder: (_, __) => const Scaffold(body: Text('vehicle-marker')),
      ),
      GoRoute(
        path: '/captain/stats',
        builder: (_, __) => const Scaffold(body: Text('stats-marker')),
      ),
      GoRoute(
        path: '/captain/withdraw',
        builder: (_, __) => const Scaffold(body: Text('withdraw-marker')),
      ),
      GoRoute(
        path: '/captain/dashboard',
        builder: (_, __) => const Scaffold(body: Text('dashboard-marker')),
      ),
      GoRoute(
        path: '/captain/wallet',
        builder: (_, __) => const Scaffold(body: Text('wallet-marker')),
      ),
      GoRoute(
        path: '/rate/:tripId',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('rate-marker-${state.pathParameters['tripId']}')),
      ),
      GoRoute(
        path: '/captain/request/:id',
        builder: (_, GoRouterState state) => Scaffold(
            body: Text('request-marker-${state.pathParameters['id']}')),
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

/// Open requests for the dashboard: the demo feed, seeded once.
List<RideRequest> demoIncomingRequests() {
  DemoStore.instance.seedCaptainFeed();
  return DemoStore.instance.requests
      .where((RideRequest r) =>
          r.status.isOpen || r.status == RequestStatus.searching)
      .toList();
}
