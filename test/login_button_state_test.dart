import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/features/auth/presentation/login_screen.dart';

Widget _host() => ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const LoginScreen(),
      ),
    );

/// A login button that draws an empty box and answers nothing is the worst
/// state this app can be in: nobody gets in. These assertions are the shape it
/// must never have — no label, or no action, on a valid phone number.
void main() {
  testWidgets('an empty phone leaves the button without an action, but with its label',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();
    final AppButton button = tester.widget<AppButton>(find.byType(AppButton).first);
    expect(button.label.trim(), isNotEmpty);
    expect(button.loading, isFalse);
    expect(button.onPressed, isNull);
  });

  testWidgets('a full phone number gives the button its action back',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '01148414661');
    await tester.pump();
    final AppButton button = tester.widget<AppButton>(find.byType(AppButton).first);
    expect(button.label.trim(), isNotEmpty);
    expect(button.loading, isFalse);
    expect(button.onPressed, isNotNull);
  });

  /// The login screen is the first thing anyone reads, and three of its lines
  /// used to disagree with each other and with the button.
  testWidgets('the login copy agrees with itself and with its button',
      (WidgetTester tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();

    // «هنبعت لك» is two words. «وهنبعتلك» is the same sentence written a second
    // way, and the screen showed both a few lines apart.
    expect(find.textContaining('هنبعتلك'), findsNothing);
    expect(find.textContaining('هنبعت لك'), findsWidgets);

    // The counter counts digits, it does not label them: «11 / 11», not
    // «11 / 11 رقم».
    expect(find.textContaining('/ 11 رقم'), findsNothing);
    expect(find.text('\u20660 / 11\u2069'), findsOneWidget);

    // The footer used to name «إرسال», a name the sign-in button does not print.
    final Iterable<String> texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((Text t) => t.data ?? '');
    final String footer = texts.firstWhere((String d) => d.contains('توافق'));
    expect(footer.contains('إرسال'), isFalse);
  });
}
