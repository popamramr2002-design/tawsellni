import 'dart:math' as math;

import 'entities/service_type.dart';

/// Fare estimate.
///
/// Per-kilometre trips:
///   raw = baseFare + (perKm * km) + (perMin * minutes)
///   suggested = max(minFare, raw)
///
/// Multi-destination trips («أكثر من وجهة») are billed by the hour instead: the
/// admin sets an hourly fare per vehicle, and every started hour is charged.
/// The rider can always override the suggestion before publishing the request.
class FareEstimate {
  const FareEstimate({
    required this.raw,
    required this.suggested,
    required this.distanceKm,
    required this.durationMin,
    required this.minFare,
    required this.serviceName,
    this.hourlyRate = 0,
    this.billableHours = 0,
  });

  final double raw;
  final double suggested;
  final double distanceKm;
  final double durationMin;
  final double minFare;
  final String serviceName;

  /// Admin hourly fare used for this quote; zero for distance-based trips.
  final double hourlyRate;

  /// Charged hours (rounded up, minimum one); zero for distance-based trips.
  final double billableHours;

  bool get isHourly => hourlyRate > 0 && billableHours > 0;

  bool get wasClampedToMinimum => raw < minFare;
}

class PricingEngine {
  const PricingEngine();

  static const List<double> quickPickFactors = <double>[0.9, 1.0, 1.1, 1.25];

  FareEstimate estimate({
    required ServiceType service,
    required double distanceKm,
    required double durationMin,
    bool roundTrip = false,
    int extraStops = 0,
    double surge = 0,
    bool multiDestination = false,
    double hourlyRate = 0,
  }) {
    final double km = math.max(0, distanceKm);
    final double minutes = math.max(0, durationMin);

    // More than one destination → hourly fare, set per vehicle by the admin.
    final double rate = hourlyRate > 0 ? hourlyRate : service.hourlyRate;
    if (multiDestination && rate > 0) {
      final double hours = math.max(1, (minutes / 60).ceilToDouble());
      final double raw = _round(rate * hours);
      final double suggested = raw < service.minFare ? service.minFare : raw;
      return FareEstimate(
        raw: raw,
        suggested: _round(suggested),
        distanceKm: km,
        durationMin: minutes,
        minFare: service.minFare,
        serviceName: service.name,
        hourlyRate: rate,
        billableHours: hours,
      );
    }

    final double raw = service.baseFare + service.perKm * km + service.perMin * minutes;
    double value = raw;
    if (roundTrip) value *= 1.85;
    if (extraStops > 0) value += service.baseFare * 0.35 * extraStops;
    value *= 1 + (surge < 0 ? 0 : surge);
    final double suggested = _round(value < service.minFare ? service.minFare : value);
    return FareEstimate(
      raw: _round(raw),
      suggested: suggested,
      distanceKm: km,
      durationMin: minutes,
      minFare: service.minFare,
      serviceName: service.name,
    );
  }

  /// Quick price chips shown next to the editable price field.
  List<double> quickPicks(double suggested) {
    final List<double> values = quickPickFactors
        .map((double f) => _roundToFive(suggested * f))
        .where((double v) => v > 0)
        .toSet()
        .toList()
      ..sort();
    return values;
  }

  double _round(double value) => (value * 100).roundToDouble() / 100;

  double _roundToFive(double value) => (value / 5).roundToDouble() * 5;
}
