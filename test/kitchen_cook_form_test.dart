import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_apply_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The cook's form is the one screen the whole feature depends on, and it is
/// the only public one: a build failure here is invisible to every other test.
/// A kitchen repository that serves the declaration's words, so the form's
/// checkbox can be tested without a database.
class _PapersKitchen extends DemoKitchenRepository {
  _PapersKitchen({this.words});

  final String? words;
  final List<String> recorded = <String>[];

  @override
  Future<String?> declarationText(String version) async => words;

  @override
  Future<void> recordDeclaration(String version, {String? applicationId}) async {
    recorded.add('${applicationId ?? '-'}@$version');
  }
}

void main() {
  testWidgets('the cook form builds, shows its fields and says the address rule',
      (WidgetTester tester) async {
    // The form carries an address and a map above the dish field now, so on the
    // default test surface the dish field is below the fold and never built —
    // which read as "the field is gone". A tall surface builds the whole form so
    // the assertions below stay exactly as they were written.
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CookApplyScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('cook-name')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-phone')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-area')), findsOneWidget);
    // If the surface ever stops being tall enough, fail loudly here rather than
    // letting the assertion below read as a missing field.
    expect(
      find.byKey(const ValueKey<String>('cook-cooks')),
      findsOneWidget,
      reason: 'the dish field is not built — the test surface is too short',
    );
    // The street and the pin came after this test was written; the tall surface
    // above is what keeps them built. If the surface stops being tall enough,
    // the assertion below fails rather than reading as a missing field.
    expect(find.byKey(const ValueKey<String>('cook-street')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-pin-map')), findsOneWidget);
    // The promise that makes the form safe to fill in.
    expect(find.byKey(const ValueKey<String>('cook-privacy-note')), findsOneWidget);
    // Her portrait is offered, and it is optional: the chip exists so the field
    // can be filled, and nothing refuses to submit when it is left empty.
    expect(find.byKey(const ValueKey<String>('cook-add-portrait')), findsOneWidget);
  });

  testWidgets('the form asks for her ID on both sides, and for the declaration',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _PapersKitchen repo = _PapersKitchen(words: 'أقرّ إني بطبخ في مطبخ بيتي.');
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
          home: CookApplyScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // Both sides of her ID are on the form, each with its own target.
    expect(find.byKey(const ValueKey<String>('cook-id-front')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cook-id-back')), findsOneWidget);
    // The declaration's words are the database's, and the tick starts empty:
    // nobody has agreed to anything by opening the form.
    expect(find.byKey(const ValueKey<String>('cook-declaration-text')), findsOneWidget);
    expect(find.text('أقرّ إني بطبخ في مطبخ بيتي.'), findsOneWidget);
    final Checkbox box = tester.widget<Checkbox>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('cook-declaration-accept')),
        matching: find.byType(Checkbox),
      ),
    );
    expect(box.value, isFalse);
    // Nothing has been recorded yet.
    expect(repo.recorded, isEmpty);
  });

  testWidgets('no words means no checkbox, not a blank agreement',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _PapersKitchen repo = _PapersKitchen();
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
          home: CookApplyScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('cook-declaration-accept')), findsNothing);
    // Her ID is still asked for: the papers are independent of the declaration.
    expect(find.byKey(const ValueKey<String>('cook-id-front')), findsOneWidget);
  });
}
