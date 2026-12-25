@Tags(['golden'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden_harness.dart';

/// The customer's door into أكل بيتي, at 390.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('kitchens home at 390', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
        goldenApp(const KitchensHomeScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(KitchensHomeScreen),
      matchesGoldenFile('baselines/kitchens_home_390.png'),
    );
  });

  testWidgets('one kitchen at 390', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    final List<Kitchen> kitchens =
        await container.read(kitchensProvider(null).future);
    await tester.pumpWidget(goldenApp(
      KitchenScreen(kitchenId: kitchens.first.id),
      container: container,
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(KitchenScreen),
      matchesGoldenFile('baselines/kitchen_390.png'),
    );
  });
}
