import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/observability/app_logger.dart';
import '../domain/entities/shipment_models.dart';

/// The fees of the shipping add-ons, owned by the admin panel.
///
/// The row is `app_settings.shipment_addons`:
/// `{ "insurance": { "fixed_fee": 15, "percent_fee": 0 }, … }`.
/// A key the admin never saved keeps the amount the app ships with
/// ([ShipmentAddOnCatalog.all]), so a release that adds an add-on still shows a
/// price before anyone edits it.
class ShipmentAddOns {
  const ShipmentAddOns._();

  static const String rowKey = 'shipment_addons';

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

      final Map<String, ({double fixedFee, double percentFee})> parsed =
          <String, ({double fixedFee, double percentFee})>{};
      value.forEach((Object? key, Object? raw) {
        if (key == null || raw is! Map) return;
        final Map<String, dynamic> map = Map<String, dynamic>.from(raw);
        parsed[key.toString()] = (
          fixedFee: _num(map['fixed_fee'] ?? map['fixedFee']),
          percentFee: _num(map['percent_fee'] ?? map['percentFee']),
        );
      });
      ShipmentAddOnCatalog.applyFees(parsed);
    } catch (error) {
      AppLogger.instance.warning('shipment add-on fees unavailable', error: error);
    }
  }

  static double _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? 0;
  }
}
