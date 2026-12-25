import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/observability/app_logger.dart';

/// One delivery priced outside every طازة region.
///
/// [fee] is what the receipt carries; [distanceCharge] and [timeCharge] are the
/// two lines the cart shows, and they add up to it.
class DeliveryQuote {
  const DeliveryQuote({
    required this.km,
    required this.minutes,
    required this.base,
    required this.distanceCharge,
    required this.timeCharge,
    required this.fee,
  });

  /// Straight-line kilometres, rounded to two decimals before pricing.
  final double km;

  /// Minutes at the panel's average speed, rounded to two decimals.
  final double minutes;

  final double base;
  final double distanceCharge;
  final double timeCharge;
  final double fee;
}

/// What طازة charges outside every region, and how far it will go.
///
/// Two `app_settings` rows, both editable in the panel:
///
///   delivery_pricing        { "base": 10, "per_km": 5, "per_minute": 0.5, "avg_kmh": 22 }
///   grocery_max_delivery_km 15
///
/// Inside a region the region's own `delivery_fee` wins; this row only prices a
/// point no region covers. The server runs the same formula, so the cart and
/// the receipt agree — [quote] is the one place either side computes it, and
/// `delivery_pricing_test.dart` pins the arithmetic.
class DeliveryPricing {
  const DeliveryPricing({
    this.base = 10,
    this.perKm = 5,
    this.perMinute = 0.5,
    this.avgKmh = 22,
    this.maxDistanceKm = 15,
  });

  static const String rowKey = 'delivery_pricing';
  static const String maxDistanceRowKey = 'grocery_max_delivery_km';

  /// The values the panel was seeded with; only used where a row is missing.
  static const DeliveryPricing fallback = DeliveryPricing();

  final double base;
  final double perKm;
  final double perMinute;
  final double avgKmh;

  /// How far طازة will deliver at all, in kilometres.
  final double maxDistanceKm;

  static DeliveryPricing _current = fallback;

  static DeliveryPricing get current => _current;

  /// Whether a delivery this far is served at all.
  bool withinLimit(double km) => _round2(km) <= maxDistanceKm;

  /// Prices [km] of straight-line distance exactly as the server does:
  /// kilometres rounded to two decimals before anything is priced, minutes
  /// from the panel's average speed, the fee rounded to two decimals.
  ///
  /// Rounding the kilometres first is what makes the receipt reproducible from
  /// the same two points — round later and the cart and the receipt disagree by
  /// a piaster on some addresses and not others.
  DeliveryQuote quote(double km) {
    final double distance = _round2(km.isFinite && km > 0 ? km : 0);
    final double minutes = _round2(avgKmh > 0 ? distance / avgKmh * 60 : 0);
    final double fee = _round2(base + perKm * distance + perMinute * minutes);
    final double distanceCharge = _round2(perKm * distance);
    return DeliveryQuote(
      km: distance,
      minutes: minutes,
      base: _round2(base),
      distanceCharge: distanceCharge,
      // Derived, not recomputed: the three lines the cart shows must add up to
      // the fee the receipt carries, even when the rounding above moved a
      // piaster.
      timeCharge: _round2(fee - _round2(base) - distanceCharge),
      fee: fee,
    );
  }

  /// Re-reads both rows; called at startup next to the other admin rows.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('app_settings')
          .select('key,value')
          .inFilter('key', <String>[rowKey, maxDistanceRowKey]);
      DeliveryPricing next = _current;
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final String key = '${raw['key']}';
        final Object? value = raw['value'];
        if (key == rowKey) {
          next = next._withPricing(value);
        } else if (key == maxDistanceRowKey) {
          next = next._withMaxDistance(value);
        }
      }
      _current = next;
    } catch (error) {
      AppLogger.instance.warning('delivery pricing unavailable', error: error);
    }
  }

  DeliveryPricing _withPricing(Object? value) {
    if (value is! Map) return this;
    return DeliveryPricing(
      base: _read(value['base'], base),
      perKm: _read(value['per_km'], perKm),
      perMinute: _read(value['per_minute'], perMinute),
      avgKmh: _read(value['avg_kmh'], avgKmh),
      maxDistanceKm: maxDistanceKm,
    );
  }

  DeliveryPricing _withMaxDistance(Object? value) {
    final double? km = _parse(value);
    return DeliveryPricing(
      base: base,
      perKm: perKm,
      perMinute: perMinute,
      avgKmh: avgKmh,
      maxDistanceKm: km != null && km > 0 ? km : maxDistanceKm,
    );
  }

  /// A missing or unreadable key keeps [fallback] — a missing price is not a
  /// free price.
  static double _read(Object? raw, double fallback) {
    final double? parsed = _parse(raw);
    return parsed != null && parsed >= 0 ? parsed : fallback;
  }

  static double? _parse(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static double _round2(double value) => (value * 100).roundToDouble() / 100;

  /// Test-only override.
  static void debugOverride(DeliveryPricing pricing) => _current = pricing;

  static void debugReset() => _current = fallback;
}
