@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/captain/data/captain_repository.dart';
import 'package:tawsellni/features/captain/presentation/widgets/captain_cash_line.dart';

import 'golden_harness.dart';

/// The cash line at the 360 × 800 surface, in both states that matter.
///
/// A widget test can prove the words are there; only an image proves the three
/// numbers sit on one line, in Arabic, without the total being clipped by the
/// cap. The narrow-phone case (320) is asserted in `captain_cash_line_test.dart`
/// as a no-overflow check; this is the readable one.
void main() {
  setUpAll(() async {
    await loadGoldenFonts();
  });

  testWidgets('he may take it, and the running total says where he lands',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: CaptainCashLine(
                cash: CaptainCashPreview(
                  dueAmount: 150,
                  ok: true,
                  reason: 'ok',
                  cashInHand: 900,
                  cap: 2000,
                  settleNowAt: 1000,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(CaptainCashLine),
      matchesGoldenFile('baselines/captain_cash_line_ok.png'),
    );
  });

  testWidgets('the gate would refuse, and says why with the numbers',
      (WidgetTester tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: CaptainCashLine(
                cash: CaptainCashPreview(
                  dueAmount: 150,
                  ok: false,
                  reason: 'settle_first',
                  cashInHand: 1900,
                  cap: 2000,
                  settleNowAt: 1000,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(CaptainCashLine),
      matchesGoldenFile('baselines/captain_cash_line_refused.png'),
    );
  });
}
