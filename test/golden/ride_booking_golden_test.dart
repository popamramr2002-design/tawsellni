// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart';

import '../support/ride_harness.dart';
import 'golden_harness.dart';

/// Three baselines of `/rides/book`: the empty form, a priced route, and the
/// dark palette. The middle one is the state that matters — the quote card, the
/// payment row and the CTA hint all render at once, and that is where a
/// 360 pt-wide overflow would appear.
void main() {
  setUpAll(loadGoldenFonts);

  Future<void> pumpBooking(
    WidgetTester tester,
    ProviderContainer container, {
    ThemeData? theme,
  }  ) async {
    final ThemeData resolved = theme ?? AppTheme.light();
    // Same switch the app sets from its resolved theme, so the dark baseline
    // renders the palette a user actually gets.
    AppColors.setDark(resolved.brightness == Brightness.dark);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: resolved,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RideBookingScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('ride booking — empty form', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = rideContainer();
    await pumpBooking(tester, container);
    await expectLater(
      find.byType(RideBookingScreen),
      matchesGoldenFile('baselines/ride_booking_empty.png'),
    );
  });

  testWidgets('ride booking — priced route', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(nasrCity());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
    await pumpBooking(tester, container);
    await expectLater(
      find.byType(RideBookingScreen),
      matchesGoldenFile('baselines/ride_booking_route.png'),
    );
  });

  testWidgets('ride booking — dark palette', (WidgetTester tester) async {
    useGoldenScreen(tester);
    final ProviderContainer container = rideContainer();
    container.read(rideBookingProvider.notifier).setFrom(maadi());
    container.read(rideBookingProvider.notifier).setTo(dokki());
    container.read(rideBookingProvider.notifier).setPaymentMethod('cash');
    await pumpBooking(tester, container, theme: AppTheme.dark());
    await expectLater(
      find.byType(RideBookingScreen),
      matchesGoldenFile('baselines/ride_booking_dark.png'),
    );
  });
}
