import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchens_home_screen.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The filter, from the customer's side: open it, pick a ceiling, see fewer
/// kitchens and a count that says how many.
///
/// The wiring is the part a model test cannot prove — a filter that computes the
/// right answer and is never read by the screen is the failure this catches.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('a price ceiling narrows the list and the count says so',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(DemoKitchenRepository()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const KitchensHomeScreen(),
          builder: (BuildContext context, Widget? child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.widgetList(find.byType(KitchenCard)).length, greaterThan(0),
        reason: 'the demo storefront drew no kitchens');
    // The demo storefront has two kitchens and six dishes; 95 is on the first
    // card, so it is the witness that the ceiling actually bit.
    expect(find.text('محشي ورق عنب'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-filter-button')));
    await tester.pumpAndSettle();

    // The sheet is a lazy list, so the price row has to be scrolled to before
    // its chip exists at all.
    await tester.scrollUntilVisible(
      find.text('أقل من 50 ج.م'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    // 50 is the first ceiling the sheet offers; the demo menu has exactly one
    // dish under it (أرز بلبن, 35).
    await tester.tap(find.text('أقل من 50 ج.م'));
    await tester.pump();
    await tester.tap(find.text('اعرض النتائج'));
    await tester.pumpAndSettle();

    // The kitchen stays — it has a dish under the ceiling — but the 95 dish is
    // gone from its card, and the count says two dishes rather than six.
    expect(find.text('محشي ورق عنب'), findsNothing,
        reason: 'a dish above the ceiling is still on the card');
    expect(tester.widgetList(find.byType(KitchenCard)).length, 2,
        reason: 'both demo kitchens have a dish under 50, so both should stay');

    final String summary = tester
        .widget<Text>(find.byKey(const ValueKey<String>('kitchen-filter-summary')))
        .data!;
    expect(summary, contains('2 طبق'), reason: 'the count is the whole point of the bar');
  });
}
