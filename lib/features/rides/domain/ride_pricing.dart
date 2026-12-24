import '../../../core/logic/tier_detector.dart';
import 'pricing_rules.dart';
import 'ride_vehicles.dart';

/// A fare broken into the four lines the price card shows.
class RideQuote {
  const RideQuote({
    required this.base,
    required this.surgeAmount,
    required this.tierMultiplier,
    required this.serviceFee,
    required this.total,
    required this.distanceKm,
  });

  /// Distance / time part before surge and before the tier multiplier.
  final double base;

  /// Extra charged for peak hours; zero off-peak.
  final double surgeAmount;

  /// `getMultiplier(tier)` (1.0 / 1.4 / 2.8) unless the admin changed it.
  final double tierMultiplier;

  /// Fixed platform fee.
  final double serviceFee;

  final double total;
  final double distanceKm;

  bool get hasSurge => surgeAmount > 0;

  /// The pound the panel used to lose.
  ///
  /// The lines are printed whole and the total is `ceil`ed, so a fare of
  /// 67.25 + 3 read «67 ج + 3 ج» above «71 ج» and a pound appeared from
  /// nowhere. This is the difference between what the lines say and what the
  /// total charges; the panel prints it as its own line whenever it is not
  /// zero, so the column adds up to the number he pays.
  double get displayGap {
    final double shown = base.roundToDouble() +
        surgeAmount.roundToDouble() +
        serviceFee.roundToDouble();
    return total - shown;
  }
}

/// Fare rules for the booking screen.
///
/// `base = vehicle.baseFare + vehicle.perKm × km`, then the peak surge, then the
/// tier multiplier, then a flat service fee and the tax percentage. Everything is
/// rounded to the nearest pound so the CTA and the receipt agree.
///
/// `service_types.min_fare` is carried on the vehicle but deliberately **not**
/// applied here yet: a floor raises the price of very short trips, which is the
/// operator's decision, not something a refactor should do on its own.
///
/// Every number has one owner in the admin panel:
///   * the vehicle's `baseFare` / `perKm` and the scope's `minFare` come from
///     `vehicle_details` / `service_types` through `VehicleFareResolver`;
///   * [serviceFee] is `app_settings.service_fee`;
///   * the tier multiplier, the surge windows and the tax come from
///     [PricingRules] (`app_settings.pricing_rules`).
/// The defaults here only apply before those rows are saved.
class RidePricingCalculator {
  const RidePricingCalculator({
    this.serviceFee = 0,
    this.rules = PricingRules.defaults,
  });

  final double serviceFee;

  /// Admin fare settings; defaults reproduce the original constants.
  final PricingRules rules;

  /// The historical peak surge (25%); kept for callers that quote it directly.
  static const double peakSurge = 0.25;

  double surgeRateAt(DateTime at) => rules.surgeRateAt(at);

  RideQuote quote({
    required RideVehicle vehicle,
    required double distanceKm,
    required RideTier tier,
    double surgeRate = 0,
  }) {
    final double km = distanceKm <= 0 ? 0 : distanceKm;
    final double base = vehicle.baseFare + vehicle.perKm * km;
    final double surge = base * (surgeRate <= 0 ? 0 : surgeRate);
    final double multiplier = rules.multiplierFor(tier);
    final double beforeTax = (base + surge) * multiplier + serviceFee;
    final double tax = beforeTax * (rules.taxPct <= 0 ? 0 : rules.taxPct / 100);
    return RideQuote(
      base: _round(base),
      surgeAmount: _round(surge),
      tierMultiplier: multiplier,
      serviceFee: _round(serviceFee),
      total: (beforeTax + tax).ceilToDouble(),
      distanceKm: km,
    );
  }

  double _round(double value) => (value * 100).roundToDouble() / 100;
}
