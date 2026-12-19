import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/logic/tier_detector.dart';

/// Admin-managed zone limits and labels (`app_settings.ride_zones`).
///
/// The same row is edited from the dashboard settings page. It decides the
/// distance fallback (`TierThresholds`), the wording shown under the map and
/// on the booking card («داخل المدينة / بين الأحياء / بين المحافظات»), and the
/// schedule window the date/time pickers allow.
class RideZoneSettings {
  const RideZoneSettings._();

  static const String rowKey = 'ride_zones';

  static const String defaultIntraLabel = 'داخل المدينة';
  static const String defaultInterLabel = 'بين الأحياء';
  static const String defaultTravelLabel = 'بين المحافظات';

  static double sameCityKm = 25;
  static double interCityKm = 120;
  static String intraLabel = defaultIntraLabel;
  static String interLabel = defaultInterLabel;
  static String travelLabel = defaultTravelLabel;
  static int minScheduleMinutes = 10;
  static int maxScheduleDays = 30;

  /// The wording for a detected tier; falls back to the built-in labels.
  static String labelFor(RideTier tier) => switch (tier) {
        RideTier.intra => intraLabel,
        RideTier.inter => interLabel,
        RideTier.travel => travelLabel,
      };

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
      final Map<String, dynamic> map = Map<String, dynamic>.from(value);

      final double inside = _double(map['inside_city_km'], sameCityKm, 1, 200);
      final double inter = _double(map['inter_city_km'], interCityKm, inside + 1, 1000);
      sameCityKm = inside;
      interCityKm = inter;
      TierThresholds.sameCityKm = inside;
      TierThresholds.interCityKm = inter;

      intraLabel = _text(map['intra_label'], defaultIntraLabel);
      interLabel = _text(map['inter_label'], defaultInterLabel);
      travelLabel = _text(map['travel_label'], defaultTravelLabel);
      minScheduleMinutes = _int(map['min_schedule_minutes'], 10, 1, 180);
      maxScheduleDays = _int(map['max_schedule_days'], 30, 1, 90);
    } catch (_) {
      // Offline or not migrated yet: keep the built-in limits.
    }
  }

  static double _double(Object? raw, double fallback, double min, double max) {
    final double? parsed = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (parsed == null || parsed < min || parsed > max) return fallback;
    return parsed;
  }

  static int _int(Object? raw, int fallback, int min, int max) {
    final int? parsed = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (parsed == null) return fallback;
    return parsed.clamp(min, max);
  }

  static String _text(Object? raw, String fallback) {
    final String text = (raw ?? '').toString().trim();
    return text.isEmpty ? fallback : text;
  }
}
