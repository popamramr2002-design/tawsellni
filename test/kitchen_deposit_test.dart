import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_checkout_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The deposit (20270218): the number, and the two ways it must not appear.
///
/// «عربون 40 دلوقتى، والباقى 160 عند التسليم» before the button, and nothing at
/// all when the owner has switched it off — a shop that prints «عربون 0.00» is a
/// shop arguing with itself.
void main() {
  Future<void> pump(WidgetTester tester, Widget child, {required List<Override> overrides}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(theme: AppTheme.light(), home: Scaffold(body: child)),
      ),
    );
    await tester.pump();
  }

  testWidgets('the two numbers are shown before he commits', (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenDepositLine(total: 200),
      overrides: <Override>[
        kitchenDepositProvider(200).overrideWith((Ref ref) async => 40.0),
      ],
    );

    final Text line =
        tester.widget<Text>(find.textContaining('40'));
    expect(line.data, contains('160'), reason: 'the remainder has to be on the same line');
  });

  testWidgets('a zero deposit shows no payment step at all', (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenDepositLine(total: 200),
      overrides: <Override>[
        kitchenDepositProvider(200).overrideWith((Ref ref) async => 0.0),
      ],
    );
    expect(find.byKey(const ValueKey<String>('kitchen-deposit-line')), findsNothing);
  });

  testWidgets('a deposit that could not be read shows nothing rather than a guess',
      (WidgetTester tester) async {
    await pump(
      tester,
      const KitchenDepositLine(total: 200),
      overrides: <Override>[
        kitchenDepositProvider(200).overrideWith((Ref ref) async => null),
      ],
    );
    expect(find.byKey(const ValueKey<String>('kitchen-deposit-line')), findsNothing);
  });

  group('the demo arithmetic matches the database', () {
    final DemoKitchenRepository repo = DemoKitchenRepository();

    test('twenty percent in the middle of the range', () async {
      expect(await repo.depositFor(200), 40);
    });

    test('the floor wins on a small order, but never above the order itself', () async {
      // 20% of 50 is 10, the floor is 20 — and 20 is still less than the order.
      expect(await repo.depositFor(50), 20);
      // 20% of 10 is 2, the floor is 20, but the order is only 10.
      expect(await repo.depositFor(10), 10);
    });

    test('the ceiling wins on a large order', () async {
      // 20% of 2000 is 400, the ceiling is 200.
      expect(await repo.depositFor(2000), 200);
    });
  });
}
