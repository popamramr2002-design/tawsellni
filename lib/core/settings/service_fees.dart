import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../observability/app_logger.dart';

/// The platform service fee, per service.
///
/// One row in `app_settings` (`service_fees`), one entry per service code, each
/// editable on its own in the panel's pricing page:
///
///   { "ride": 3, "delivery_agent": 0, "ship": 5, "grocery": 0, "school": 0 }
///
/// The fee used to be a single number — `service_fee` — plus a literal in the
/// ride calculator, another in the shipping calculator and a third in the طازة
/// cart, so a service could not be priced on its own and the panel could not
/// reach any of them. [fallback] carries the values those literals shipped with,
/// and only applies to a database where the row does not exist yet.
class ServiceFees {
  const ServiceFees._();

  static const String rowKey = 'service_fees';

  /// The values the app shipped with, per service. Migration 20270107 seeds the
  /// same numbers, so a rider sees no change on the day the row appears.
  static const Map<String, double> fallback = <String, double>{
    'ride': 3,
    'delivery_agent': 0,
    'ship': 5,
    'grocery': 0,
    'school': 0,
    // 20270210: a kitchen order prices its fee here like every other service,
    // seeded to the 3 the kitchens column used to carry by default, so no
    // customer's total moves on the day the row appears.
    'kitchen': 3,
  };

  /// Codes that are aliases of a service the panel prices.
  static const Map<String, String> aliases = <String, String>{
    'market': 'grocery',
    'scooter': 'ride',
    'parcel': 'ship',
    'freight': 'ship',
    'inside_city': 'ride',
    'intercity': 'ride',
  };

  static Map<String, double> _fees = fallback;

  /// The fee for one service code, or the shipped fallback.
  static double forService(String code) {
    final String key = aliases[code] ?? code;
    return _fees[key] ?? fallback[key] ?? 0;
  }

  static Map<String, double> get all => _fees;

  /// Re-reads the row; called at startup next to the other admin rows.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      final Object? value = row?['value'];
      if (value is! Map) return;
      final Map<String, double> parsed = <String, double>{...fallback};
      value.forEach((Object? key, Object? raw) {
        if (key == null) return;
        final double? fee = raw is num ? raw.toDouble() : double.tryParse('$raw');
        if (fee != null && fee >= 0) parsed[key.toString()] = fee;
      });
      _fees = parsed;
    } catch (error) {
      AppLogger.instance.warning('service fees unavailable', error: error);
    }
  }

  /// Test-only override.
  static void debugOverride(Map<String, double> fees) => _fees = fees;

  static void debugReset() => _fees = fallback;
}
