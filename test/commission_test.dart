import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/captain/domain/commission.dart';
import 'package:tawsellni/features/captain/domain/entities/captain_models.dart';

void main() {
  const CommissionCalculator calculator = CommissionCalculator();
  const List<CaptainLevel> levels = CaptainLevel.fallback;

  group('CommissionCalculator.rateFor', () {
    test('starter level keeps the base commission', () {
      expect(calculator.rateFor(levels.first), 10);
    });

    test('each tier subtracts its discount points', () {
      expect(calculator.rateFor(_level('bronze', 3)), 7);
      expect(calculator.rateFor(_level('silver', 5)), 5);
      expect(calculator.rateFor(_level('gold', 8)), 2);
      expect(calculator.rateFor(_level('diamond', 12)), 0);
    });

    test('rate never becomes negative', () {
      expect(calculator.rateFor(_level('beyond', 25)), 0);
    });

    test('missing level falls back to the base rate', () {
      expect(calculator.rateFor(null), 10);
    });
  });

  group('CommissionCalculator.breakdown', () {
    test('deducts commission from the final price', () {
      final CommissionBreakdown result =
          calculator.breakdown(price: 100, level: _level('gold', 8));
      expect(result.ratePercent, 2);
      expect(result.commission, 2);
      expect(result.netEarning, 98);
      expect(result.discountPoints, 8);
    });

    test('rounds money to two decimals', () {
      final CommissionBreakdown result = calculator.breakdown(price: 87.35);
      expect(result.commission, 8.74); // 87.35 * 10% = 8.735 -> 8.74
      expect(result.netEarning, 78.61);
    });

    test('zero price yields zero commission', () {
      final CommissionBreakdown result = calculator.breakdown(price: 0);
      expect(result.commission, 0);
      expect(result.netEarning, 0);
    });
  });

  group('CommissionCalculator.levelFor', () {
    test('picks the highest tier the captain qualifies for', () {
      final CaptainLevel level = calculator.levelFor(
        monthlyTrips: 130,
        monthlyComplaints: 1,
        levels: levels,
      );
      expect(level.name, 'ذهبي');
      expect(level.commissionDiscount, 8);
    });

    test('complaints block a tier that would otherwise qualify', () {
      final CaptainLevel level = calculator.levelFor(
        monthlyTrips: 130,
        monthlyComplaints: 6,
        levels: levels,
      );
      // Six complaints exceed every tier's allowance (3/2/1/0), so only starter remains.
      expect(level.name, 'مبتدئ');

      final CaptainLevel gold = calculator.levelFor(
        monthlyTrips: 80,
        monthlyComplaints: 1,
        levels: levels,
      );
      expect(gold.name, 'ذهبي');
      expect(gold.commissionDiscount, 8);
    });

    test('a new captain without trips is a starter', () {
      expect(
        calculator.levelFor(monthlyTrips: 0, monthlyComplaints: 0, levels: levels).name,
        'مبتدئ',
      );
    });

    test('falls back to the lowest tier with an empty table', () {
      final CaptainLevel level =
          calculator.levelFor(monthlyTrips: 10, monthlyComplaints: 0, levels: const <CaptainLevel>[]);
      expect(level.name, 'مبتدئ');
    });
  });

  test('renewal countdown ends at the first day of next month', () {
    expect(calculator.daysUntilRenewal(DateTime(2026, 11, 17)), 14);
    expect(calculator.daysUntilRenewal(DateTime(2026, 11, 30)), 1);
  });
}

CaptainLevel _level(String name, double discount) =>
    CaptainLevel(id: name, name: name, commissionDiscount: discount);
