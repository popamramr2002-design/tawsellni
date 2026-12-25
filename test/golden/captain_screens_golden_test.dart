@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_stats.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';
import 'package:tawsellni/features/captain/presentation/captain_dashboard_screen.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_earnings_screen.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ride_requests_screen.dart';
import 'package:tawsellni/features/captain/presentation/screens/captain_ship_requests_screen.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

import '../support/captain_drawer_harness.dart';
import 'golden_harness.dart';

/// Three baselines for the screens Part J added, so a regression in the captain
/// chrome (app bar, drawer button, chips, cards) shows up as a diff.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    // The dashboard renders request cards with a timestamp; the app initializes
    // this at startup, so the golden must too. Scoped to this file: doing it in
    // the shared harness changed every other baseline's date text.
    await initializeDateFormatting('ar', null);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    ProviderContainer container,
  ) async {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => screen),
        GoRoute(
            path: '/:rest',
            builder: (_, __) => const Scaffold(body: Text('marker'))),
      ],
    );
    await tester.pumpWidget(goldenRouterApp(router, container: container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('captain ride requests', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = captainDrawerContainer(
      pending: <RideRequest>[
        RideRequest(
          id: 'r-golden-1',
          riderId: 'rider-1',
          serviceTypeId: 'intra',
          pickup: const GeoPoint(
              lat: 30.01, lng: 31.20, address: 'المعادي، القاهرة'),
          dropoff: const GeoPoint(
              lat: 30.05, lng: 31.24, address: 'مدينة نصر، القاهرة'),
          distanceKm: 8.4,
          durationMin: 24,
          suggestedPrice: 60,
          riderPrice: 65,
          status: RequestStatus.searching,
          createdAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    await pump(tester, const CaptainRideRequestsScreen(), container);
    await expectLater(
      find.byType(CaptainRideRequestsScreen),
      matchesGoldenFile('baselines/captain_ride_requests.png'),
    );
  });

  testWidgets('captain ship requests', (WidgetTester tester) async {
    useGoldenScreen(tester);
    await pump(
        tester, const CaptainShipRequestsScreen(), captainDrawerContainer());
    await expectLater(
      find.byType(CaptainShipRequestsScreen),
      matchesGoldenFile('baselines/captain_ship_requests.png'),
    );
  });

  testWidgets('captain earnings', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = captainDrawerContainer(
      summary: const WalletSummary(
        balance: 1500,
        monthEarnings: 500,
        monthCommission: 50,
        monthTrips: 5,
      ),
      transactions: <WalletTransaction>[
        WalletTransaction(
          id: 'tx-golden-1',
          type: WalletTransactionType.tripEarning,
          amount: 120,
          createdAt: DateTime(2026, 1, 2),
          note: 'أرباح رحلة',
        ),
      ],
      stats: <CaptainPeriod, CaptainStats>{
        CaptainPeriod.today:
            statsOf(CaptainPeriod.today, trips: 2, gross: 100, commission: 10),
      },
    );
    await pump(tester, const CaptainEarningsScreen(), container);
    await expectLater(
      find.byType(CaptainEarningsScreen),
      matchesGoldenFile('baselines/captain_earnings.png'),
    );
  });

  // The screen he looks at most, and the one that changed four times in a night.
  // A baseline now means the next change has to argue with a picture.
  testWidgets('captain dashboard', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = captainDrawerContainer(
      captainProfile: const CaptainProfile(
        userId: 'captain-1',
        name: 'كريم',
        active: true,
        lat: 30.02,
        lng: 31.21,
        vehicle: VehicleInfo(
          id: 'v-1',
          type: 'private',
          brand: 'تويوتا',
          model: 'كورولا',
          plate: 'أ ب ج 123',
          verified: true,
          isActive: true,
        ),
        vehicles: <VehicleInfo>[
          VehicleInfo(
            id: 'v-1',
            type: 'private',
            brand: 'تويوتا',
            model: 'كورولا',
            plate: 'أ ب ج 123',
            verified: true,
            isActive: true,
          ),
        ],
      ),
      pending: <RideRequest>[
        RideRequest(
          id: 'r-golden-1',
          riderId: 'rider-1',
          serviceTypeId: 'intra',
          pickup: const GeoPoint(
              lat: 30.01, lng: 31.20, address: 'المعادي، القاهرة'),
          dropoff: const GeoPoint(
              lat: 30.05, lng: 31.24, address: 'مدينة نصر، القاهرة'),
          distanceKm: 8.4,
          durationMin: 24,
          suggestedPrice: 60,
          riderPrice: 65,
          status: RequestStatus.searching,
          createdAt: DateTime(2026, 1, 1),
        ),
      ],
    );
    await pump(tester, const CaptainDashboardScreen(), container);
    await expectLater(
      find.byType(CaptainDashboardScreen),
      matchesGoldenFile('baselines/captain_dashboard.png'),
    );
  });
}
