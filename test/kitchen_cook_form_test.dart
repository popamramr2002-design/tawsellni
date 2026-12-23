import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_apply_screen.dart';

/// The cook's form is the one screen the whole feature depends on, and it is
/// the only public one: a build failure here is invisible to every other test.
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
}
