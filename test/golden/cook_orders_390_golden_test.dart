@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// The cook's order queue, at the size she holds it.
///
/// This is the screen an order waits on: if it does not show her the order, the
/// customer waits forever and the cook never knows why.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  for (final double width in <double>[360, 390]) {
    testWidgets('cook orders at $width', (WidgetTester tester) async {
      useGoldenScreen(tester, width: width, height: 844);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
          goldenApp(const CookOrdersScreen(), container: container));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(CookOrdersScreen),
        matchesGoldenFile('baselines/cook_orders_${width.toInt()}.png'),
      );
    });
  }
}
