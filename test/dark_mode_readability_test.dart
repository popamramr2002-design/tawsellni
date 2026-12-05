import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/profile/presentation/settings_screen.dart';
import 'package:tawsellni/features/rides/presentation/ride_booking_screen.dart';
import 'package:tawsellni/features/rides/providers/ride_providers.dart' show RideMode;
import 'package:tawsellni/features/shipping/presentation/shipping_booking_screen.dart';

import 'support/ride_harness.dart';
import 'support/ship_harness.dart';

void _assertReadable() {
  for (final Text text in find.byType(Text).evaluate().map((e) => e.widget as Text)) {
    final Color? color = text.style?.color;
    if (color == null) continue;
    expect(color, isNot(AppColors.background));
    expect(color, isNot(AppColors.surface));
  }
}

void main() {
  testWidgets('settings screen stays readable in dark mode', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ride booking screen stays readable in dark mode', (WidgetTester tester) async {
    useTallScreen(tester);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));
    final container = rideContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: RideBookingScreen(mode: RideMode.any),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shipping booking screen stays readable in dark mode', (WidgetTester tester) async {
    useTallScreen(tester);
    AppColors.setDark(true);
    addTearDown(() => AppColors.setDark(false));
    final container = shipContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: ShippingBookingScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    _assertReadable();
    expect(tester.takeException(), isNull);
  });
}
