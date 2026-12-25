import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:tawsellni/core/errors/app_exception.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/presentation/widgets/captain_cash_line.dart';

/// The cash gate's refusal, and the line that says it before he taps (20270209,
/// 20270213).
///
/// The line's job is the running total: what he holds, what this order adds, and
/// where that leaves him against the cap — read before he presses, not after he
/// is refused.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('ar', 'EG'),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(12), child: child)),
      ),
    );
    await tester.pump();
  }

  group('the line reads as a running total', () {
    testWidgets('three numbers, and where they sit against the cap', (WidgetTester tester) async {
      await pump(
        tester,
        const CaptainCashLine(
          cash: CaptainCashPreview(
            dueAmount: 150,
            ok: true,
            reason: 'ok',
            cashInHand: 400,
            cap: 2000,
            settleNowAt: 1000,
          ),
        ),
      );

      final String line = tester
          .widget<Text>(find.byKey(const ValueKey<String>('captain-cash-line')))
          .data!;
      expect(line, contains('400'));
      expect(line, contains('150'));
      expect(line, contains('550'));
      // The app's own formatter, separators included: «2,000» is how every other
      // figure on a captain's screen reads.
      expect(line, contains('2,000'));
      // 550 is still under the settle line, so nothing else is said.
      expect(find.byKey(const ValueKey<String>('captain-cash-note')), findsNothing);
    });

    testWidgets('crossing the settle line is said before he presses', (WidgetTester tester) async {
      await pump(
        tester,
        const CaptainCashLine(
          cash: CaptainCashPreview(
            dueAmount: 150,
            ok: true,
            reason: 'ok',
            cashInHand: 900,
            cap: 2000,
            settleNowAt: 1000,
          ),
        ),
      );

      // 900 + 150 = 1050, past the 1000 line: he may take this one, and then he
      // must settle before the next. A wall he meets afterwards is not a rule.
      expect(
        tester.widget<Text>(find.byKey(const ValueKey<String>('captain-cash-note'))).data,
        contains('1,000'),
      );
    });

    testWidgets('a refusal says why, with the numbers still on the line', (WidgetTester tester) async {
      await pump(
        tester,
        const CaptainCashLine(
          cash: CaptainCashPreview(
            dueAmount: 150,
            ok: false,
            reason: 'settle_first',
            cashInHand: 1900,
            cap: 2000,
            settleNowAt: 1000,
          ),
        ),
      );

      expect(
        tester.widget<Text>(find.byKey(const ValueKey<String>('captain-cash-line'))).data,
        contains('1,900'),
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey<String>('captain-cash-note'))).data,
        contains('1,000'),
      );
    });

    testWidgets('the three numbers fit a 320-wide phone without clipping', (WidgetTester tester) async {
      // The narrowest screen the app supports, with the widest numbers this line
      // will ever print: an overflow here is a captain reading a chopped total.
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ar', 'EG'),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(12),
              child: CaptainCashLine(
                cash: CaptainCashPreview(
                  dueAmount: 1250,
                  ok: false,
                  reason: 'settle_first',
                  cashInHand: 1950,
                  cap: 2000,
                  settleNowAt: 1000,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('silent on a request with no kitchen cash', (WidgetTester tester) async {
      await pump(
        tester,
        const CaptainCashLine(
          cash: CaptainCashPreview(dueAmount: 0, ok: true, reason: 'no_cash', cashInHand: 0),
        ),
      );
      expect(find.byKey(const ValueKey<String>('captain-cash-line')), findsNothing);
    });

    testWidgets('silent when the preview could not be read', (WidgetTester tester) async {
      await pump(tester, const CaptainCashLine(cash: null));
      expect(find.byKey(const ValueKey<String>('captain-cash-line')), findsNothing);
    });
  });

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
