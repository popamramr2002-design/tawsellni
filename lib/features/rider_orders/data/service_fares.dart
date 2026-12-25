import 'package:supabase_flutter/supabase_flutter.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';

import '../../../core/config/app_config.dart';
import '../../../core/observability/app_logger.dart';
import '../../rides/domain/ride_vehicles.dart';
import '../../shipping/domain/ship_pricing.dart';
import 'vehicle_details.dart';

/// One fare row of `service_types` — the row the admin panel's pricing page
/// edits (`base_fare`, `per_km`, `per_min`, `min_fare`).
///
/// The fare rows are scoped (`inside_city`, `intercity`, `freight`, `parcel`),
/// so a scope row is the price of *every* vehicle inside that scope unless the
/// admin priced one vehicle on its own in `vehicle_details`.
class ServiceFare {
  const ServiceFare({
    this.baseFare = 0,
    this.perKm = 0,
    this.perMin = 0,
    this.minFare = 0,
  });

  final double baseFare;
  final double perKm;
  final double perMin;
  final double minFare;

  /// A row with no fare at all is treated as absent, so the built-in fallback
  /// keeps the screen priced instead of showing zero.
  bool get isUsable => baseFare > 0 || perKm > 0;

  factory ServiceFare.fromMap(Map<String, dynamic> map) => ServiceFare(
        baseFare: _num(map['base_fare']),
        perKm: _num(map['per_km']),
        perMin: _num(map['per_min']),
        minFare: _num(map['min_fare']),
      );

  static double _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? 0;
  }
}

/// The one line of a fare the booking screen shows.
class FareLine {
  const FareLine({required this.baseFare, required this.perKm, required this.minFare});

  final double baseFare;
  final double perKm;
  final double minFare;
}

/// `service_types` fares, read once at startup next to the other admin rows.
///
/// This is the scope-level half of the pricing source of truth: the admin's
/// pricing page owns these numbers, the vehicle form in the same panel can price
/// one vehicle on its own (`vehicle_details.<scope>:<label>.base_fare`), and
/// [VehicleFareResolver] applies the order between them.
class ServiceFares {
  const ServiceFares._();

  static Map<String, ServiceFare> _byCode = const <String, ServiceFare>{};

  static ServiceFare? forCode(String code) => _byCode[code];

  static Map<String, ServiceFare> get all => _byCode;

  /// Re-reads the fare rows; called at startup and on pull-to-refresh.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('service_types')
          .select('code, base_fare, per_km, per_min, min_fare, active')
          .eq('active', true);
      final Map<String, ServiceFare> parsed = <String, ServiceFare>{};
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final String code = (raw['code'] ?? '').toString();
        if (code.isEmpty) continue;
        parsed[code] = ServiceFare.fromMap(Map<String, dynamic>.from(raw));
      }
      _byCode = parsed;
    } catch (error) {
      AppLogger.instance.warning('service fares unavailable', error: error);
    }
  }

  /// Test-only override.
  static void debugOverride(Map<String, ServiceFare> fares) => _byCode = fares;

  static void debugReset() => _byCode = const <String, ServiceFare>{};
}

/// Decides the base fare and the per-kilometre rate of one vehicle.
///
/// The order is fixed so exactly one place can win, and it never guesses:
///   1. the vehicle's own fare in `vehicle_details` (`ride:private`,
///      `inside_city:ملاكي`, `freight:نقل` …) — set in the panel's vehicle form;
///   2. the scope's fare row in `service_types` — set in the panel's pricing page;
///   3. the value the app ships with, which only applies to a database that has
///      neither, and which is logged so a stale copy cannot pass unnoticed.
class VehicleFareResolver {
  const VehicleFareResolver._();

  /// Ride vehicles: the per-class row from `service_vehicle_types` first, then
  /// the `ride:<key>` / `<scope>:<label>` entry in `app_settings`, then the
  /// zone's own fare.
  ///
  /// [classFare] is the admin's row for this vehicle inside this service, and
  /// it outranks the zone on purpose: a فان and a موتوسيكل do not cost the same
  /// to run, and a zone-level number can only ever describe one of them. A row
  /// with no fare set is not an answer — it falls through to the zone, which is
  /// why every class quoted the same price while the columns were empty.
  static FareLine forRide(
    RideVehicle vehicle, {
    required String scopeCode,
    ServiceVehicleType? classFare,
  }) {
    final double? classBase = classFare?.baseFare;
    final double? classPerKm = classFare?.perKm;
    final VehicleDetail? own =
        (classBase != null && classBase > 0)
            ? VehicleDetail(baseFare: classBase, perKm: classPerKm ?? 0)
            : VehicleDetailsSettings.forKey('ride:${vehicle.key}') ??
                VehicleDetailsSettings.forKey('$scopeCode:${vehicle.label}');
    final ServiceFare? scope = ServiceFares.forCode(scopeCode);
    return _decide(
      own: own,
      scope: scope,
      fallbackBase: vehicle.baseFare,
      fallbackPerKm: vehicle.perKm,
      describe: 'ride:${vehicle.key} ($scopeCode)',
    );
  }

  /// Shipping vehicles: `<scope>:<label>` first (that is the key the panel's
  /// vehicle form writes for freight), then `ship:<key>`.
  static FareLine forShip(ShipVehicle vehicle, {required String scopeCode}) {
    final VehicleDetail? own =
        VehicleDetailsSettings.forKey('$scopeCode:${vehicle.label}') ??
            VehicleDetailsSettings.forKey('ship:${vehicle.key}');
    final ServiceFare? scope = ServiceFares.forCode(scopeCode);
    return _decide(
      own: own,
      scope: scope,
      fallbackBase: vehicle.baseFare,
      fallbackPerKm: vehicle.perKm,
      describe: '${vehicle.key} ($scopeCode)',
    );
  }

  static FareLine _decide({
    required VehicleDetail? own,
    required ServiceFare? scope,
    required double fallbackBase,
    required double fallbackPerKm,
    required String describe,
  }) {
    if (own != null && own.hasFare) {
      return FareLine(
        baseFare: own.baseFare,
        perKm: own.perKm > 0 ? own.perKm : (scope?.perKm ?? fallbackPerKm),
        minFare: scope?.minFare ?? 0,
      );
    }
    if (scope != null && scope.isUsable) {
      return FareLine(baseFare: scope.baseFare, perKm: scope.perKm, minFare: scope.minFare);
    }
    AppLogger.instance.warning(
      'no admin fare for $describe — using the built-in fallback '
      '($fallbackBase + $fallbackPerKm/km). Save the row in the admin panel.',
    );
    return FareLine(baseFare: fallbackBase, perKm: fallbackPerKm, minFare: 0);
  }
}
