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
import 'package:tawsellni/features/kitchens/presentation/kitchen_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// What the kitchen page claims, pinned: open or closed in one word, a filter
/// built from the sections the menu actually has, and a rating that never
/// invents a number.
class _TestKitchenRepository extends DemoKitchenRepository {
  _TestKitchenRepository({
    required this.kitchen,
    required this.menu,
    required this.value,
    this.ratingFails = false,
  });

  final Kitchen kitchen;
  final List<KitchenDish> menu;
  final KitchenRating value;
  final bool ratingFails;

  @override
  Future<Kitchen?> kitchenById(String id) async => kitchen;

  @override
  Future<List<KitchenDish>> dishes(String kitchenId) async => menu;

  @override
  Future<KitchenRating> rating(String kitchenId) async {
    if (ratingFails) throw const KitchenException('offline');
    return value;
  }
}
void main() {
  const String id = 'k1';

  Kitchen kitchen({bool open = true}) => Kitchen(
        id: id,
        name: 'مطبخ الوعد',
        area: 'فيصل',
        isOpen: open,
        deliveryFee: 15,
        prepMinutes: 45,
      );

  const List<KitchenDish> dishes = <KitchenDish>[
    KitchenDish(id: 'd1', kitchenId: id, name: 'ملوخية', price: 50, section: 'اكل بيتي'),
    KitchenDish(id: 'd2', kitchenId: id, name: 'محشي', price: 60, section: 'اكل بيتي'),
    KitchenDish(id: 'd3', kitchenId: id, name: 'كنافة', price: 40, section: 'حلو'),
  ];

  Future<void> pump(
    WidgetTester tester, {
    required bool open,
    List<KitchenDish> menu = dishes,
    KitchenRating rating = KitchenRating.empty,
    bool ratingFails = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          // One seam, the one the app uses: a repository that answers for this
          // kitchen. Overriding the providers directly left the rating family
          // stuck in loading, which is a test artefact, not app behaviour.
          kitchenRepositoryProvider.overrideWithValue(
            _TestKitchenRepository(
              kitchen: kitchen(open: open),
              menu: menu,
              value: rating,
              ratingFails: ratingFails,
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: KitchenScreen(kitchenId: id),
        ),
      ),
    );
    // Two reads in sequence: the kitchen, then the rating it renders. One pump
    // per read, or the rating is still loading when the assertions run.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('an open kitchen says so, in one word, on the header', (WidgetTester tester) async {
    await pump(tester, open: true);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('kitchen-status-chip')), findsOneWidget);
    expect(find.text('مفتوح دلوقتي'), findsOneWidget);
    expect(find.text('مقفول دلوقتي'), findsNothing);
  });

  testWidgets('a closed kitchen says that instead', (WidgetTester tester) async {
    await pump(tester, open: false);
    expect(find.text('مقفول دلوقتي'), findsOneWidget);
    expect(find.text('مفتوح دلوقتي'), findsNothing);
  });

  testWidgets('the chips come from the menu, and filtering hides the other section',
      (WidgetTester tester) async {
    await pump(tester, open: true);
    expect(find.byKey(const ValueKey<String>('kitchen-section-chips')), findsOneWidget);
    expect(find.text('الكل'), findsOneWidget);
    expect(find.text('اكل بيتي'), findsWidgets);
    expect(find.text('حلو'), findsWidgets);
    // Every dish is on the page before a filter is chosen.
    expect(find.byKey(const ValueKey<String>('dish-d3')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-section-حلو')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('dish-d3')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-d1')), findsNothing);
    expect(find.byKey(const ValueKey<String>('dish-d2')), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('kitchen-section-all')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('dish-d1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dish-d3')), findsOneWidget);
  });

  testWidgets('a one-section menu gets no chips, because there is nothing to choose',
      (WidgetTester tester) async {
    await pump(
      tester,
      open: true,
      menu: const <KitchenDish>[
        KitchenDish(id: 'd1', kitchenId: id, name: 'ملوخية', price: 50, section: 'اكل بيتي'),
      ],
    );
    expect(find.byKey(const ValueKey<String>('kitchen-section-chips')), findsNothing);
  });

  testWidgets('a kitchen nobody has rated says so, and prints no number',
      (WidgetTester tester) async {
    await pump(tester, open: true);
    expect(find.byKey(const ValueKey<String>('kitchen-rating-empty')), findsOneWidget);
    expect(find.text('لسه مفيش تقييمات'), findsOneWidget);
    // No invented average, no stars with nothing behind them.
    expect(find.byKey(const ValueKey<String>('kitchen-rating')), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
  });

  testWidgets('a real rating prints the average and the count', (WidgetTester tester) async {
    await pump(
      tester,
      open: true,
      rating: const KitchenRating(count: 3, avgStars: 4.5),
    );
    expect(find.byKey(const ValueKey<String>('kitchen-rating')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('kitchen-rating-empty')), findsNothing);
    expect(find.textContaining('4.5'), findsOneWidget);
    expect(find.textContaining('3'), findsWidgets);
  });

  testWidgets('a failed rating read is not a zero rating', (WidgetTester tester) async {
    await pump(tester, open: true, ratingFails: true);
    expect(find.byKey(const ValueKey<String>('kitchen-rating')), findsNothing);
    expect(find.byKey(const ValueKey<String>('kitchen-rating-empty')), findsNothing);
    // The page itself still renders: the status chip is on the header.
    expect(find.byKey(const ValueKey<String>('kitchen-status-chip')), findsOneWidget);
  });
}
