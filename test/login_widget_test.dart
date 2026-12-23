import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/presentation/login_screen.dart';

void main() {
  testWidgets('login screen renders phone field and disabled send button', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('عمهم'), findsOneWidget);
    // The phone tab label and the field label carry the same copy.
    expect(find.text('رقم الهاتف'), findsNWidgets(2));
    expect(find.byType(TextFormField), findsOneWidget);

    final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull, reason: 'send must stay disabled until the number is valid');
  });

  testWidgets('entering a valid Egyptian number enables sending', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '01012345678');
    await tester.pump();

    // The isolate characters are the fix: without them the two numbers paint
    // right to left and the counter reads backwards.
    expect(find.text('\u206611 / 11\u2069 رقم'), findsOneWidget);
    final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNotNull);
  });
}
