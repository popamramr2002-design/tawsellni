import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/features/auth/presentation/login_screen.dart';

/// A login button that draws an empty box and answers nothing is the worst
/// state this app can be in: nobody gets in. These assertions are the shape it
/// must never have — no label, or no action, on a valid phone number.
void main() {
  Widget host() => ProviderScope(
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

  testWidgets('an empty phone leaves the button without an action, but with its label',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pump();
    final AppButton button = tester.widget<AppButton>(find.byType(AppButton).first);
    expect(button.label.trim(), isNotEmpty);
    expect(button.loading, isFalse);
    expect(button.onPressed, isNull);
  });

  testWidgets('a full phone number gives the button its action back',
      (WidgetTester tester) async {
    await tester.pumpWidget(host());
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '01148414661');
    await tester.pump();
    final AppButton button = tester.widget<AppButton>(find.byType(AppButton).first);
    expect(button.label.trim(), isNotEmpty);
    expect(button.loading, isFalse);
    expect(button.onPressed, isNotNull);
  });
}
