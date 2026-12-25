import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_stats.dart';
import 'package:tawsellni/features/captain/presentation/providers/captain_providers.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/rider_orders/data/orders_repository.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';
import 'package:tawsellni/features/shipping/data/shipment_repository.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/data/demo_shipment_repository.dart';
import 'package:tawsellni/features/shipping/providers/shipment_providers.dart';
import 'package:tawsellni/features/school/presentation/providers/school_providers.dart';
import 'package:tawsellni/features/support/domain/entities/support_models.dart';
import 'package:tawsellni/features/support/presentation/notifications_screen.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

import 'captain_harness.dart';

/// The Arabic ARB map, so an assertion names the same string the screen reads
/// instead of hard-coding it twice.
final AppLocalizations testL10n =
    AppLocalizations.fromMap(AppLocalizations.arabic, kArabicStrings);

/// Container for the Part J captain tests.
///
/// Every list the six drawer screens read is overridden with an explicit value:
/// the tests are about what the screen does with pending/assigned/empty data,
/// not about reaching a demo repository.
ProviderContainer captainDrawerContainer({
  List<RideRequest> pending = const <RideRequest>[],
  bool failPending = false,
  List<RideRequest> scheduled = const <RideRequest>[],
  Trip? activeTrip,
  List<Trip> completed = const <Trip>[],
  List<SchoolSubscription> schoolRuns = const <SchoolSubscription>[],
  List<SchoolSubscription> availableSchoolLines = const <SchoolSubscription>[],
  CaptainProfile? captainProfile,
  List<AppNotification> notifications = const <AppNotification>[],
  WalletSummary? summary,
  List<WalletTransaction> transactions = const <WalletTransaction>[],
  List<Shipment> availableShipments = const <Shipment>[],
  ShipmentRepository? shipmentRepository,
  KitchenRepository? kitchenRepository,
  AppUser? user,
  Map<CaptainPeriod, CaptainStats>? stats,
  List<Override> extraOverrides = const <Override>[],
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      ...extraOverrides,
      // The drawer builds its role rows from the roles the account holds, so a
      // captain's drawer needs a signed-in captain. Without one there are no
      // role rows at all - which is correct in production and was silently true
      // in every test that used this container.
      currentUserProvider.overrideWithValue(
        user ??
            const AppUser(
              id: DemoStore.captainId,
              phone: '201000000011',
              role: UserRole.captain,
              roles: <UserRole>[UserRole.rider, UserRole.captain],
              name: 'كريم',
              roleSelected: true,
            ),
      ),
      captainRepositoryProvider.overrideWithValue(demoCaptainRepository()),
      captainProfileProvider.overrideWith(
        (Ref ref) async => captainProfile ?? DemoStore.instance.captain,
      ),
      documentsRepositoryProvider.overrideWithValue(demoDocumentsRepository()),
      walletRepositoryProvider.overrideWithValue(demoCaptainWallet()),
      walletRepositoryFamilyProvider.overrideWith((Ref ref, bool captain) => demoCaptainWallet()),
      ordersRepositoryProvider.overrideWithValue(
        OrdersRepository(client: null, demo: true, userId: DemoStore.captainId),
      ),
      // A StreamProvider needs a stream even for static data.
      // The auction feed is a stream even when the test only cares about an
      // empty list; overriding it keeps the screen off the demo repository.
      shipmentRepositoryProvider.overrideWithValue(
        shipmentRepository ?? DemoShipmentRepository(),
      ),
      // The kitchen row reads the owner answer; a test that cares about it
      // overrides the repository instead of leaning on demo state.
      if (kitchenRepository != null)
        kitchenRepositoryProvider.overrideWithValue(kitchenRepository),
      availableShipmentsProvider.overrideWith(
        (Ref ref) => Stream<List<Shipment>>.value(availableShipments),
      ),
      nearbyRequestsProvider.overrideWith(
        (Ref ref) => failPending
            ? Stream<List<RideRequest>>.error(const AppException('feed down'))
            : Stream<List<RideRequest>>.value(pending),
      ),
      scheduledRequestsProvider.overrideWith((Ref ref) async => scheduled),
      activeTripProvider.overrideWith((Ref ref) async => activeTrip),
      completedTripsProvider.overrideWith((Ref ref) async => completed),
      captainSchoolRunsProvider.overrideWith((Ref ref) async => schoolRuns),
      availableSchoolLinesProvider.overrideWith((Ref ref) async => availableSchoolLines),
      notificationsProvider.overrideWith((Ref ref) async => notifications),
      walletSummaryForProvider.overrideWith(
        (Ref ref, bool captain) async =>
            summary ??
            const WalletSummary(balance: 0, monthEarnings: 0, monthCommission: 0, monthTrips: 0),
      ),
      walletTransactionsForProvider.overrideWith(
        (Ref ref, bool captain) async => transactions,
      ),
      captainStatsProvider.overrideWith(
        (Ref ref, CaptainPeriod period) async =>
            stats?[period] ?? statsOf(period, trips: 0, gross: 0, commission: 0),
      ),
    ],
  );
  return container;
}

/// A `CaptainStats` with only the three numbers the earnings screen shows.
CaptainStats statsOf(
  CaptainPeriod period, {
  required int trips,
  required double gross,
  required double commission,
}) =>
    CaptainStats(
      period: period,
      trips: trips,
      gross: gross,
      commission: commission,
      distanceKm: 0,
      acceptanceRate: 0,
      averageRating: 0,
      ratingCount: 0,
      hourlyTrips: const <int>[],
      recentRatings: const <RatingEntry>[],
    );

/// Router with one marker per drawer destination, so a tap is asserted by the
/// destination it opened rather than by building the real screen.
Widget captainDrawerApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/captain/request/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-request-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/captain/trip/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-trip-${state.pathParameters['id']}')),
      ),
      // The record of a finished trip: `/captain/trips/<id>`, one `s` away from
      // the live trip above, so the marker name says which one was opened.
      GoRoute(
        path: '/captain/trips/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-trip-record-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/captain/school-trip/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-school-trip-${state.pathParameters['id']}')),
      ),
      GoRoute(path: '/captain/profile', builder: (_, __) => const Scaffold(body: Text('marker-profile'))),
      GoRoute(path: '/captain/dashboard', builder: (_, __) => const Scaffold(body: Text('marker-dashboard'))),
      GoRoute(
        path: '/captain/ride-requests',
        builder: (_, __) => const Scaffold(body: Text('marker-ride-requests')),
      ),
      GoRoute(
        path: '/captain/ship-requests',
        builder: (_, __) => const Scaffold(body: Text('marker-ship-requests')),
      ),
      GoRoute(
        path: '/ship/tracking/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('marker-ship-tracking-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/captain/school-trips',
        builder: (_, __) => const Scaffold(body: Text('marker-school-trips')),
      ),
      GoRoute(path: '/captain/earnings', builder: (_, __) => const Scaffold(body: Text('marker-earnings'))),
      GoRoute(
        path: '/captain/trips-history',
        builder: (_, __) => const Scaffold(body: Text('marker-trips-history')),
      ),
      GoRoute(
        path: '/captain/notifications',
        builder: (_, __) => const Scaffold(body: Text('marker-notifications')),
      ),
      GoRoute(path: '/captain/settings', builder: (_, __) => const Scaffold(body: Text('marker-settings'))),
      GoRoute(path: '/captain/wallet', builder: (_, __) => const Scaffold(body: Text('marker-wallet'))),
      GoRoute(path: '/captain/withdraw', builder: (_, __) => const Scaffold(body: Text('marker-withdraw'))),
      // The role rows: the work a held role opens, and the flow each invitation
      // hands over to.
      GoRoute(path: '/cook', builder: (_, __) => const Scaffold(body: Text('marker-cook'))),
      GoRoute(path: '/role-activation', builder: (_, __) => const Scaffold(body: Text('marker-role-activation'))),
      GoRoute(path: '/role', builder: (_, __) => const Scaffold(body: Text('marker-role'))),
      GoRoute(path: '/onboarding', builder: (_, __) => const Scaffold(body: Text('marker-onboarding'))),
      GoRoute(path: '/kitchens', builder: (_, __) => const Scaffold(body: Text('marker-kitchens'))),
      GoRoute(path: '/kitchens/apply', builder: (_, __) => const Scaffold(body: Text('marker-cook-apply'))),
      GoRoute(path: '/rider/home', builder: (_, __) => const Scaffold(body: Text('marker-rider-home'))),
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

/// Opens the captain drawer from a screen's app bar and settles the animation.
Future<void> openCaptainDrawer(WidgetTester tester, String serviceId) async {
  await tester.tap(find.byKey(ValueKey<String>('captain-drawer-btn-$serviceId')));
  await tester.pumpAndSettle();
}
