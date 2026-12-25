import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_menu_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

import 'golden/golden_harness.dart';

/// A button floating over a list is only safe if the list can get out from
/// under it. The last dish is the one she most recently added and the one she is
/// most likely to switch off, so it is the row that must be reachable.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
    await initializeDateFormatting('ar', null);
  });

  testWidgets('the last dish clears the add button', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);
    await tester
        .pumpWidget(goldenApp(const CookMenuScreen(), container: container));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    final Finder list = find.byKey(const ValueKey<String>('cook-menu-list'));
    expect(list, findsOneWidget);

    // All the way down, the way she would scroll.
    for (int i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -600));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    final Rect fab =
        tester.getRect(find.byKey(const ValueKey<String>('cook-add-dish')));
    final Finder lastSwitch = find.byType(Switch).last;
    final Rect row = tester.getRect(lastSwitch);

    expect(
      row.bottom,
      lessThanOrEqualTo(fab.top),
      reason: 'the last dish ends at ${row.bottom}, the add button starts at '
          '${fab.top}: ${fab.top - row.bottom} of clearance',
    );
    expect(lastSwitch.hitTestable(), findsOneWidget,
        reason: 'the last dish switch must be tappable, not just laid out');
  });
}
