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
}

/// Fare rules for the booking screen.
///
/// `base = vehicle.baseFare + vehicle.perKm × km`, then the peak surge, then the
/// tier multiplier from Step 5, then a flat service fee and the tax percentage.
/// Everything is rounded to the nearest pound so the CTA and the receipt agree.
///
/// The tier multiplier, the surge windows and the tax come from
/// [PricingRules] — the admin's `app_settings.pricing_rules` row when it exists,
/// [PricingRules.defaults] otherwise (DEBT-028). With the defaults the numbers
/// are exactly the ones Steps 5–11 shipped.
class RidePricingCalculator {
  const RidePricingCalculator({
    this.serviceFee = 3,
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
