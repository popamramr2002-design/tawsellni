import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';

/// A wallet ride that cannot be paid must say so, in words a rider can act on.
///
/// The database refuses the request at insert
/// (`requests_wallet_must_cover_price`, migration 20270190) because a client
/// check is bypassed by anyone with the API. The sentence below is what the
/// rider reads when that refusal arrives; without it the refusal reaches the
/// screen as a generic error, which is the same silence in a different font.
void main() {
  test('the refusal has a sentence that names the wallet and the way out', () {
    final String? message = kArabicStrings['errorInsufficientBalance'];
    expect(message, isNotNull);
    expect(message!.contains('محفظة'), isTrue, reason: message);
    // It must offer the alternative, not only state the problem.
    expect(message.contains('كاش'), isTrue, reason: message);
  });

  test('the refusal is not the generic backend sentence', () {
    expect(
      kArabicStrings['errorInsufficientBalance'],
      isNot(kArabicStrings['errorBackend']),
    );
  });
}
