import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/presentation/login_screen.dart';

void main() {
  testWidgets('email tab create-account switches to sign-up form', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('البريد الإلكتروني').first);
    await tester.pumpAndSettle();

    final Finder createAccount = find.byKey(const ValueKey<String>('login-create-account'));
    await tester.ensureVisible(createAccount);
    await tester.pumpAndSettle();
    await tester.tap(createAccount);
    await tester.pumpAndSettle();

    // Sign-up mode shows the confirm password field and the create-account button.
    expect(find.text('تأكيد كلمة المرور'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('إنشاء حساب جديد'), findsOneWidget);
  });
}
