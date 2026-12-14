// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rides/presentation/ride_tracking_screen.dart';

import 'golden_harness.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('ride tracking - default (light, RTL)', (tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(const RideTrackingScreen(rideId: 'test-ride-001')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(RideTrackingScreen),
      matchesGoldenFile('baselines/ride_tracking_default.png'),
    );
  });
}
