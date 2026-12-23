import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/auth/data/auth_repository.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/auth/presentation/login_screen.dart';
import 'package:tawsellni/features/auth/presentation/providers/auth_controller.dart';

/// A repository whose password sign-in always answers the same refusal, so the
/// screen's handling of a lockout can be tested without a server.
class _LockedRepository extends AuthRepository {
  _LockedRepository() : super(client: null, demo: true);

  @override
  Future<AppUser> signInWithPassword({
    required String phone,
    required String password,
  }) async {
    throw const AppException(
      'محاولات كثيرة',
      code: 'too_many_attempts',
      retryAfterSeconds: 900,
    );
  }
}

Widget _screen({bool otpEnabled = true, AuthRepository? repository}) {
  return ProviderScope(
    overrides: <Override>[
      otpLoginEnabledProvider.overrideWith((ref) async => otpEnabled),
      if (repository != null) authRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar', 'EG'),
      home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
    ),
  );
}

Future<void> _fill(WidgetTester tester, {required String phone, required String password}) async {
  await tester.enterText(find.byType(TextFormField), phone);
  await tester.enterText(find.byKey(const ValueKey<String>('login-password')), password);
  await tester.pump();
}

void main() {
  testWidgets('login screen renders the phone field and a disabled sign-in', (WidgetTester tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('عمهم'), findsOneWidget);
    // The phone tab label and the field label carry the same copy.
    expect(find.text('رقم الهاتف'), findsNWidgets(2));
    expect(find.byType(TextFormField), findsOneWidget);

    // The password is a numeric field of its own, not a text password.
    final TextField password =
        tester.widget<TextField>(find.byKey(const ValueKey<String>('login-password')));
    expect(password.keyboardType, TextInputType.number,
        reason: 'the password is digits, so the phone must open the number pad');
    expect(password.obscureText, isTrue);

    final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull, reason: 'sign-in must stay disabled until both fields are valid');
  });

  testWidgets('a valid number alone is not enough: the password is eight digits', (WidgetTester tester) async {
    await tester.pumpWidget(_screen());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '01012345678');
    await tester.pump();

    // The isolate characters are the fix: without them the two numbers paint
    // right to left and the counter reads backwards.
    expect(find.text('\u206611 / 11\u2069 رقم'), findsOneWidget);
    FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull, reason: 'the number without a password is not a sign-in');

    await tester.enterText(find.byKey(const ValueKey<String>('login-password')), '1234567');
    await tester.pump();
    button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull, reason: 'seven digits is short of eight');

    await tester.enterText(find.byKey(const ValueKey<String>('login-password')), '48271930');
    await tester.pump();
    button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNotNull);
  });

  testWidgets('the code is offered beside the password when the switch is on', (WidgetTester tester) async {
    await tester.pumpWidget(_screen(otpEnabled: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('login-use-otp')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('login-otp-off')), findsNothing);
  });

  testWidgets('the code is not offered at all when the admin switched it off', (WidgetTester tester) async {
    await tester.pumpWidget(_screen(otpEnabled: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('login-use-otp')), findsNothing);
    expect(find.byKey(const ValueKey<String>('login-otp-off')), findsOneWidget);
    // The password stays: turning the code off must not leave the screen with no
    // way in at all.
    expect(find.byKey(const ValueKey<String>('login-password')), findsOneWidget);
  });

  testWidgets('a lockout says how long to wait and disables sign-in', (WidgetTester tester) async {
    await tester.pumpWidget(_screen(repository: _LockedRepository()));
    await tester.pumpAndSettle();

    await _fill(tester, phone: '01012345678', password: '48271930');
    // Scroll to the button the way a person would: on a short viewport the
    // primary action can sit below the fold, and tap() does not scroll.
    await tester.ensureVisible(find.byKey(const ValueKey<String>('login-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('login-submit')));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('lockout-notice')), findsOneWidget);
    // Fifteen minutes, said in minutes, from the server's retry_after.
    expect(find.textContaining('15'), findsWidgets);

    final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull, reason: 'the lock is on, so the button must not spend another try');

    // Run the countdown out so no periodic timer outlives the test.
    await tester.pump(const Duration(seconds: 901));
    expect(find.byKey(const ValueKey<String>('lockout-notice')), findsNothing);
  });
}
