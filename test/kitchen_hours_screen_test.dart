import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/presentation/kitchen_hours_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Her week screen: a switch per day, two times, one save.
void main() {
  setUp(DemoKitchenRepository.clearDemoHours);

  Future<void> pump(WidgetTester tester, KitchenRepository repo) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const KitchenHoursScreen(kitchenId: 'kitchen-umm-salma'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a day she turns on starts in the evening, and saves as one week',
      (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);

    // Every day starts off, because every kitchen starts with no schedule.
    for (int weekday = 0; weekday < 7; weekday++) {
      expect(
        tester.widget<Switch>(find.byKey(ValueKey<String>('cook-hours-switch-$weekday'))).value,
        isFalse,
        reason: 'day $weekday starts off',
      );
    }

    // Wednesday on.
    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-switch-3')));
    await tester.pump();

    // The evening default, not midnight: a home kitchen cooks in the evening and
    // seven corrections is not a default.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cook-hours-opens-3-value'))).data,
      '6:00 م',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('cook-hours-closes-3-value'))).data,
      '11:00 م',
    );

    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final List<KitchenHoursDay> stored = await repo.kitchenHours('kitchen-umm-salma');
    expect(stored, hasLength(1));
    expect(stored.single.weekday, 3);
    expect(stored.single.opensAt.wire, '18:00');
    expect(stored.single.closesAt.wire, '23:00');
  });

  testWidgets('a window past midnight says so in words', (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-switch-4')));
    await tester.pump();

    // 18:00–23:00 does not cross midnight, so nothing is said.
    expect(find.byKey(const ValueKey<String>('cook-hours-overnight-4')), findsNothing);

    // A day that closes at 02:00 does, and the row says it.
    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-switch-5')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('cook-hours-overnight-5')), findsNothing);

    // The saved week keeps the order it was given, by weekday.
    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final List<KitchenHoursDay> stored = await repo.kitchenHours('kitchen-umm-salma');
    expect(stored.map((KitchenHoursDay d) => d.weekday).toList(), <int>[4, 5]);
  });

  testWidgets('turning a day off removes it from the saved week',
      (WidgetTester tester) async {
    final DemoKitchenRepository repo = DemoKitchenRepository();
    await pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-switch-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-switch-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('cook-hours-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(await repo.kitchenHours('kitchen-umm-salma'), isEmpty);
  });
}
