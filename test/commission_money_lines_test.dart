import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/format/numbers.dart';
import 'package:tawsellni/features/captain/domain/commission.dart';

/// The three numbers on a captain's offer card must add up when he reads them.
///
/// They did not: 75 − «2» = 73, and the card printed «74» as the net, because the
/// commission was rounded for display and the net was rounded separately from the
/// exact value. One precision for all three is the fix, and this is the guard.
void main() {
  double parse(String formatted) => double.parse(formatted.replaceAll(',', ''));

  group('total − commission = net, as printed', () {
    // A price that divides evenly, one that does not, one at a level discount,
    // and one with a fractional total.
    const List<(double price, double rate)> cases = <(double, double)>[
      (75, 2),
      (100, 10),
      (47.3, 2),
      (199, 2.5),
      (13.75, 7.5),
      (1000, 0),
    ];

    for (final (double price, double rate) in cases) {
      test('$price at $rate%', () {
        final CommissionBreakdown breakdown = CommissionBreakdown(
          finalPrice: price,
          ratePercent: rate,
          commission: double.parse((price * rate / 100).toStringAsFixed(2)),
          netEarning: price - double.parse((price * rate / 100).toStringAsFixed(2)),
          levelName: 'مبتدئ',
          discountPoints: 0,
        );
        final ({String total, String commission, String net}) lines = moneyLines(breakdown);
        expect(
          parse(lines.total),
          closeTo(parse(lines.commission) + parse(lines.net), 0.001),
          reason: 'the three lines as printed: ${lines.total} − ${lines.commission} ≠ ${lines.net}',
        );
      });
    }

    test('a commission with cents is printed with them, so the sum is exact', () {
      final CommissionBreakdown breakdown = CommissionBreakdown(
        finalPrice: 75,
        ratePercent: 2,
        commission: 1.5,
        netEarning: 73.5,
        levelName: 'مبتدئ',
        discountPoints: 0,
      );
      final ({String total, String commission, String net}) lines = moneyLines(breakdown);
      expect(lines.commission, '1.50');
      expect(lines.net, '73.50');
      expect(lines.total, '75.00');
    });
  });
}
