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
    expect(find.byKey(const ValueKey<String>('cook-cooks')), findsOneWidget);
    // The promise that makes the form safe to fill in.
    expect(find.byKey(const ValueKey<String>('cook-privacy-note')), findsOneWidget);
  });
}
