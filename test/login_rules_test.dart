import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/app_config.dart';
import 'package:tawsellni/features/auth/domain/login_rules.dart';

void main() {
  group('the two lengths are deliberately different', () {
    test('the code is six digits and the password is eight', () {
      expect(AppConfig.otpLength, 6);
      expect(AppConfig.passwordLength, 8);
      expect(LoginRules.otpLength, 6);
      expect(LoginRules.passwordLength, 8);
      // Nothing unifies them: this assertion exists so a later "tidy-up" that
      // makes them one constant fails here instead of in the owner's hands.
      expect(AppConfig.otpLength == AppConfig.passwordLength, isFalse);
    });

    test('the server-side constant matches', () {
      // `supabase/functions/_shared/phone.ts` declares PASSWORD_LENGTH = 8; this
      // is the client half of that agreement.
      expect(AppConfig.passwordLength, 8);
      expect(AppConfig.codeAttempts, 3);
    });
  });

  group('what a usable password is', () {
    test('eight digits is the only shape', () {
      expect(LoginRules.isPasswordShaped('48271930'), isTrue);
      expect(LoginRules.isPasswordShaped('4827193'), isFalse);
      expect(LoginRules.isPasswordShaped('482719300'), isFalse);
      expect(LoginRules.isPasswordShaped('4827193a'), isFalse);
      expect(LoginRules.isPasswordShaped('482719 0'), isFalse);
      // Six is the code's length, not the password's.
      expect(LoginRules.isPasswordShaped('482719'), isFalse);
    });

    test('empty, short, repeated and sequential each have their own problem', () {
      expect(LoginRules.passwordProblem(''), PasswordProblem.empty);
      expect(LoginRules.passwordProblem('1234'), PasswordProblem.wrongLength);
      expect(LoginRules.passwordProblem('00000000'), PasswordProblem.repeated);
      expect(LoginRules.passwordProblem('99999999'), PasswordProblem.repeated);
      expect(LoginRules.passwordProblem('12345678'), PasswordProblem.sequence);
      expect(LoginRules.passwordProblem('87654321'), PasswordProblem.sequence);
      expect(LoginRules.passwordProblem('48271930'), isNull);
      expect(LoginRules.passwordProblem('11111112'), isNull);
    });
  });

  group('the wait a lockout shows', () {
    test('is never less than one minute', () {
      expect(LoginRules.waitMinutes(0), 1);
      expect(LoginRules.waitMinutes(-5), 1);
      expect(LoginRules.waitMinutes(1), 1);
    });

    test('rounds up, so the screen never says zero while the lock is on', () {
      expect(LoginRules.waitMinutes(60), 1);
      expect(LoginRules.waitMinutes(61), 2);
      expect(LoginRules.waitMinutes(900), 15);
      expect(LoginRules.waitMinutes(899), 15);
    });
  });
}
