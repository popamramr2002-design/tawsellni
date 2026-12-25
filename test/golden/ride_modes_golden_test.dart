@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';

import '../support/ride_harness.dart';
import 'golden_harness.dart';

/// Two baselines: the in-city and the out-of-city booking screens. They differ
/// in title, badge, picker and vehicle list, so a regression in the split shows
/// up as a diff in the right one.
void main() {
  setUpAll(loadGoldenFonts);

  Future<void> pumpMode(WidgetTester tester, RideMode mode) async {
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(nasrCity());
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(path: '/', builder: (_, __) => RideBookingScreen(mode: mode)),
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

  testWidgets('ride booking — intra city', (WidgetTester tester) async {
    useGoldenScreen(tester);
    await pumpMode(tester, RideMode.intra);
    await expectLater(
      find.byType(RideBookingScreen),
      matchesGoldenFile('baselines/ride_intra_screen.png'),
    );
  });

  testWidgets('ride booking — inter city', (WidgetTester tester) async {
    useGoldenScreen(tester);
    await pumpMode(tester, RideMode.inter);
    await expectLater(
      find.byType(RideBookingScreen),
      matchesGoldenFile('baselines/ride_inter_screen.png'),
    );
  });
}
