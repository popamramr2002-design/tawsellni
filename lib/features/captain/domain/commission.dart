import '../../../core/settings/app_settings.dart';
import 'entities/captain_models.dart';

/// Result of applying a level to a trip price. Kept as a value object so the same
/// numbers can be shown to the captain and asserted in unit tests.
class CommissionBreakdown {
  const CommissionBreakdown({
    required this.finalPrice,
    required this.ratePercent,
    required this.commission,
    required this.netEarning,
    required this.levelName,
    required this.discountPoints,
  });

  final double finalPrice;
  final double ratePercent;
  final double commission;
  final double netEarning;
  final String levelName;
  final double discountPoints;

  @override
  String toString() =>
      'CommissionBreakdown(price: $finalPrice, rate: $ratePercent%, commission: $commission)';
}

/// Company commission rules:
///   rate = baseRate - level.commissionDiscount   (never below 0)
///   commission = round(price * rate / 100, 2)
///
/// [baseRate] is the admin's `commission_rides` (through
/// [AppSettings.commissionRides]); the captain providers pass it in. The default
/// is the fallback that applies before that row is saved, and it equals the seed
/// `company_commission_rate()` returns, so the screen and the charge agree.
class CommissionCalculator {
  const CommissionCalculator({
    this.baseRate = AppSettings.fallbackCommissionRides,
    this.exactRate,
  });

  final double baseRate;

  /// The rate the money actually charges this captain, read from
  /// `my_commission_rate()`: an admin override for a window, else the company
  /// rate, minus his level discount. It already carries the level discount, so
  /// when it is known it is used as it is and [baseRate] is not consulted.
  ///
  /// Null when it could not be read (demo mode, offline), and then the app
  /// falls back to [baseRate] minus the level: the same arithmetic, from the
  /// settings row instead of the server.
  final double? exactRate;

  double rateFor(CaptainLevel? level) {
    final double? exact = exactRate;
    if (exact != null) return exact < 0 ? 0 : exact;
    final double discount = level?.commissionDiscount ?? 0;
    final double rate = baseRate - discount;
    return rate < 0 ? 0 : rate;
  }

  CommissionBreakdown breakdown({required double price, CaptainLevel? level}) {
    final double rate = rateFor(level);
    final double commission = _round2(price * rate / 100);
    return CommissionBreakdown(
      finalPrice: _round2(price),
      ratePercent: rate,
      commission: commission,
      netEarning: _round2(price - commission),
      levelName: level?.name ?? 'مبتدئ',
      discountPoints: level?.commissionDiscount ?? 0,
    );
  }

  /// Picks the best tier the captain qualifies for: highest minTrips met, complaints under the cap.
  CaptainLevel levelFor({
    required int monthlyTrips,
    required int monthlyComplaints,
    required List<CaptainLevel> levels,
  }) {
    final List<CaptainLevel> eligible = levels
        .where((CaptainLevel l) =>
            monthlyTrips >= l.minTrips && monthlyComplaints <= l.maxComplaints)
        .toList()
      ..sort((CaptainLevel a, CaptainLevel b) => a.minTrips.compareTo(b.minTrips));
    if (eligible.isEmpty) {
      return levels.isEmpty
          ? const CaptainLevel(id: 'starter', name: 'مبتدئ')
          : (levels.toList()..sort((CaptainLevel a, CaptainLevel b) => a.sort.compareTo(b.sort))).first;
    }
    return eligible.last;
  }

  /// Days remaining until the level is recalculated (month end).
  int daysUntilRenewal(DateTime now) {
    final DateTime nextMonth = DateTime(now.year, now.month + 1, 1);
    return nextMonth.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  double _round2(double value) => (value * 100).roundToDouble() / 100;
}
