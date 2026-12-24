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
import 'package:tawsellni/features/kitchens/presentation/cook_orders_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// Her panel's clock: the same two answers the storefront already reads.
///
/// Three states, and the middle one is the one that was missing. Before
/// 20270171 this strip could only see her switch, so a kitchen outside its own
/// hours looked open to the one person who could have opened it, and the
/// customer's card was the only screen that knew why no order was arriving.
class _ClockKitchen extends DemoKitchenRepository {
  _ClockKitchen({required this.kitchen});

  final CookKitchen kitchen;

  @override
  Future<List<CookKitchen>> myKitchens() async => <CookKitchen>[kitchen];
}

void main() {
  CookKitchen kitchen({required bool isOpen, bool? isOpenNow, DateTime? opensNextAt}) =>
      CookKitchen(
        id: 'k1',
        name: 'مطبخ أم سلمى',
        area: 'فيصل',
        isOpen: isOpen,
        isOpenNow: isOpenNow,
        opensNextAt: opensNextAt,
      );

  Future<void> pump(WidgetTester tester, KitchenRepository repo) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[kitchenRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CookOrdersScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  test('a missing clock column is no clock, never "closed"', () {
    // The database before 20270171, and every kitchen with no week set. The
    // switch alone decides, exactly as it does tonight.
    expect(kitchen(isOpen: true).isOpenNow, isNull);
    expect(kitchen(isOpen: true).opensNextAt, isNull);
  });

  test('the server can say closed while her switch is still on', () {
    final CookKitchen k = kitchen(
      isOpen: true,
      isOpenNow: false,
      opensNextAt: DateTime(2026, 12, 25, 18, 0),
    );
    expect(k.isOpen, isTrue, reason: 'her switch is her own');
    expect(k.isOpenNow, isFalse);
    expect(kitchenOpeningLabel(k.opensNextAt!, DateTime(2026, 12, 24, 21, 30)),
        'يفتح بكرة 6:00 م');
  });

  testWidgets('closed by her own week, the panel says when she opens',
      (WidgetTester tester) async {
    final DateTime opensAt = DateTime.now().add(const Duration(days: 3));
    final DateTime onTheHour = DateTime(opensAt.year, opensAt.month, opensAt.day, 18);
    await pump(
      tester,
      _ClockKitchen(
        kitchen: kitchen(isOpen: true, isOpenNow: false, opensNextAt: onTheHour),
      ),
    );
    expect(tester.takeException(), isNull);
    // The switch is on, and the panel still tells the truth about the clock.
    expect(find.text('مفتوح النهارده'), findsNothing);
    expect(find.text('مقفول النهارده'), findsOneWidget);
    final Finder clock = find.byKey(const ValueKey<String>('cook-kitchen-opens-next'));
    expect(clock, findsOneWidget);
    expect(tester.widget<Text>(clock).data, startsWith('مقفول دلوقتي — '));
    expect(tester.widget<Text>(clock).data, contains('6:00 م'));
  });

  testWidgets('closed by her switch with no clock claims no time',
      (WidgetTester tester) async {
    await pump(
      tester,
      _ClockKitchen(kitchen: kitchen(isOpen: false)),
    );
    expect(find.text('مقفول النهارده'), findsOneWidget);
    // A kitchen with no week set must never invent an opening time.
    expect(find.byKey(const ValueKey<String>('cook-kitchen-opens-next')), findsNothing);
  });

  testWidgets('an open kitchen says nothing about opening', (WidgetTester tester) async {
    await pump(
      tester,
      _ClockKitchen(kitchen: kitchen(isOpen: true, isOpenNow: true)),
    );
    expect(find.text('مفتوح النهارده'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-kitchen-opens-next')), findsNothing);
  });
}
