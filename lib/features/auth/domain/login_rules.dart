import '../../../core/config/app_config.dart';

/// What is wrong with a chosen password, as a code rather than a sentence.
///
/// The sentence lives in the ARB; the rule lives here, so the login screen, the
/// set-password sheet and the tests cannot disagree about what eight digits are.
enum PasswordProblem {
  /// Nothing typed yet.
  empty,

  /// The wrong number of digits — the commonest mistake, and it names the length.
  wrongLength,

  /// One digit repeated: `00000000`.
  repeated,

  /// A straight run, up or down: `12345678`, `87654321`.
  sequence,
}

/// The sign-in rules, in one place.
///
/// Both lengths are the owner's decision and they are deliberately different: the
/// OTP is six digits (read off a message, typed fast), the password is eight
/// (chosen, remembered). Nothing here unifies them.
class LoginRules {
  const LoginRules._();

  static const int passwordLength = AppConfig.passwordLength;
  static const int otpLength = AppConfig.otpLength;

  /// Digits only, exactly [passwordLength] of them.
  static bool isPasswordShaped(String value) =>
      RegExp('^\\d{$passwordLength}\$').hasMatch(value);

  /// The first thing wrong with a password, or null when it is usable.
  ///
  /// Checked in the order a person can act on: length first (it is the visible
  /// mistake), then the two shapes that are technically eight digits but are the
  /// first entries of every guessing list.
  static PasswordProblem? passwordProblem(String value) {
    final String digits = value.trim();
    if (digits.isEmpty) return PasswordProblem.empty;
    if (!isPasswordShaped(digits)) return PasswordProblem.wrongLength;
    if (RegExp(r'^(\d)\1+$').hasMatch(digits)) return PasswordProblem.repeated;
    if (_isRun(digits)) return PasswordProblem.sequence;
    return null;
  }

  static bool _isRun(String digits) {
    bool up = true;
    bool down = true;
    for (int i = 1; i < digits.length; i++) {
      final int previous = digits.codeUnitAt(i - 1);
      final int current = digits.codeUnitAt(i);
      if (current != previous + 1) up = false;
      if (current != previous - 1) down = false;
    }
    return up || down;
  }

  /// The wait a lockout means, in whole minutes, never less than one.
  ///
  /// The server answers in seconds; a person reads minutes. Rounding up is the
  /// honest direction: telling someone to wait one minute when the lock has
  /// fifty seconds left is fine, telling them zero is not.
  static int waitMinutes(int retryAfterSeconds) {
    if (retryAfterSeconds <= 0) return 1;
    return (retryAfterSeconds / 60).ceil();
  }
}
