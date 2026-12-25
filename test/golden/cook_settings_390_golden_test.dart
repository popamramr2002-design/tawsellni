@Tags(<String>['golden'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_settings_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// Her kitchen's settings: what the customer sees, and what she wants changed.
void main() {
  setUpAll(() async {
    // Her settings carry a map, and the tile layer asks the platform for a cache
    // directory. No plugin answers in a test, so the whole screen throws before
    // it draws. A directory is all it wants.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => '/tmp',
    );
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  for (final double width in <double>[360, 390]) {
    testWidgets('cook settings at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
          goldenApp(const CookSettingsScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookSettingsScreen),
        matchesGoldenFile('baselines/cook_settings_${width.toInt()}.png'),
      );
    });
  }
}
