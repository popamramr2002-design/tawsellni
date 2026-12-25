import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';

/// The cash gate's refusal, and the line that says it before he taps (20270209,
/// 20270213).
///
/// Two things have to hold: the captain reads a sentence he can act on rather
/// than the code, and the preview carries the numbers the screen prints.
void main() {
  group('the refusal reads as a thing he can do', () {
    test('the database hint wins over the generic sentence', () {
      final AppException error = AppException.from(
        const PostgrestException(
          message: 'CASH_GATE_REFUSED',
          code: 'P0001',
          hint: 'لازم تسلّم الكاش اللي معاك قبل ما تاخد طلب كاش جديد.',
        ),
      );
      expect(error.message, 'لازم تسلّم الكاش اللي معاك قبل ما تاخد طلب كاش جديد.');
    });

    test('without a hint it still never shows the code', () {
      final AppException error = AppException.from(
        const PostgrestException(message: 'CASH_GATE_REFUSED', code: 'P0001'),
      );
      expect(error.message, isNot(contains('CASH_GATE_REFUSED')));
      expect(error.message, kArabicStrings['errorCashGateRefused']);
    });

    test('an unrelated server failure is untouched', () {
      final AppException error = AppException.from(
        const PostgrestException(message: 'permission denied', code: '42501'),
      );
      expect(error.code, 'unauthorized');
    });
  });

  group('the preview carries the numbers the line prints', () {
    test('settle first, with what he holds', () {
      final CaptainCashPreview preview = CaptainCashPreview.fromMap(<String, dynamic>{
        'due_amount': 150,
        'ok': false,
        'reason': 'settle_first',
        'cash_in_hand': 1900,
        'settle_now_at': 1000,
        'cap': 2000,
      });
      expect(preview.dueAmount, 150);
      expect(preview.ok, isFalse);
      expect(preview.reason, 'settle_first');
      expect(preview.cashInHand, 1900);
      expect(preview.settleNowAt, 1000);
    });

    test('a cash order he may take', () {
      final CaptainCashPreview preview = CaptainCashPreview.fromMap(<String, dynamic>{
        'due_amount': 80,
        'ok': true,
        'reason': 'ok',
        'cash_in_hand': 0,
      });
      expect(preview.ok, isTrue);
      expect(preview.cashInHand, 0);
    });
  });
}
