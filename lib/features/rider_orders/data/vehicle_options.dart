import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';

/// Admin-managed options for one vehicle card: whether it is offered at all and
/// the hourly fare charged when the rider picks more than one destination.
///
/// The row lives in `app_settings` under [rowKey] as
/// `{ "freight:نقل": { "visible": true, "hourly_rate": 220 } }`, which is the
/// same key used for the card's artwork (`inside_city:ملاكي`, `freight:فان` …),
/// so the dashboard edits one row per vehicle.
class VehicleOption {
  const VehicleOption({this.visible = true, this.hourlyRate = 0});

  final bool visible;
  final double hourlyRate;

  factory VehicleOption.fromMap(Map<String, dynamic> map) {
    final Object? rate = map['hourly_rate'] ?? map['hourlyRate'];
    return VehicleOption(
      visible: map['visible'] != false,
      hourlyRate: rate is num ? rate.toDouble() : double.tryParse('$rate') ?? 0,
    );
  }
}

class VehicleOptionsSettings {
  const VehicleOptionsSettings._();

  static const String rowKey = 'vehicle_options';

  static Map<String, VehicleOption> _options = const <String, VehicleOption>{};

  /// Whether a vehicle card is offered to riders. Unknown keys stay visible, so
  /// a fresh install never hides a service by accident.
  static bool isVisible(String key) => _options[key]?.visible ?? true;

  /// Admin hourly fare for this vehicle, or `null` when not configured.
  static double? hourlyRateFor(String key) {
    final VehicleOption? option = _options[key];
    if (option == null || option.hourlyRate <= 0) return null;
    return option.hourlyRate;
  }

  static Map<String, VehicleOption> get all => _options;

  /// Re-reads the admin row; called at startup and on pull-to-refresh.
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

      final Map<String, VehicleOption> parsed = <String, VehicleOption>{};
      value.forEach((Object? key, Object? raw) {
        if (key == null || raw is! Map) return;
        parsed[key.toString()] = VehicleOption.fromMap(
          Map<String, dynamic>.from(raw),
        );
      });
      _options = parsed;
    } catch (_) {
      // A missing table or an offline device must never block startup.
    }
  }
}
