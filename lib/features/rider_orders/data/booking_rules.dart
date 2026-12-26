import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/settings/address_rules.dart';
import '../../rides/data/address_search_service.dart';

/// Booking rules the admin edits once and the whole rider flow obeys:
/// the least shipment description a freight/parcel order needs, how many extra
/// stops a rider may add, how many addresses an account may keep, and which
/// payment method is preselected.
class BookingRules {
  const BookingRules._();

  static const String rowKey = 'booking_rules';

  static const int _defaultShipmentNotesMinChars = 10;
  static const int _defaultMaxExtraStops = 5;
  static const String _defaultPaymentMethod = 'cash';

  static int _shipmentNotesMinChars = _defaultShipmentNotesMinChars;
  static int _maxExtraStops = _defaultMaxExtraStops;
  static String _defaultPaymentMethodValue = _defaultPaymentMethod;

  /// Minimum characters of shipment description for «طرود» / «الشحن والنقل».
  static int get shipmentNotesMinChars => _shipmentNotesMinChars;

  /// Extra stops a rider can add on top of pickup and destination.
  static int get maxExtraStops => _maxExtraStops;

  /// `cash` or `wallet`, used when a fresh order draft is created.
  static String get defaultPaymentMethod => _defaultPaymentMethodValue;

  /// Re-reads the admin row; called at startup and every time the home screen is
  /// refreshed, so a changed rule applies without reinstalling.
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

      _shipmentNotesMinChars = _positiveInt(
        map['shipment_notes_min_chars'],
        fallback: _defaultShipmentNotesMinChars,
        min: 1,
        max: 200,
      );
      _maxExtraStops = _positiveInt(
        map['max_extra_stops'],
        fallback: _defaultMaxExtraStops,
        min: 0,
        max: 10,
      );
      // How many addresses an account may keep. Read here, used everywhere,
      // through `AddressRules` so no screen carries the number itself.
      AddressRules.apply(map['max_saved_addresses']);

      // Which geocoding service the map lookups go to. The public Nominatim
      // asks that an app be able to move without a software update; this is the
      // switch. Empty means the public server.
      AddressSearchService.configure(
        host: (map['geocoder_host'] ?? '').toString(),
      );
      final String method = (map['default_payment_method'] ?? '').toString();
      _defaultPaymentMethodValue =
          method == 'wallet' || method == 'cash' ? method : _defaultPaymentMethod;
    } catch (_) {
      // Offline or not migrated yet: keep the safe defaults above.
    }
  }

  static int _positiveInt(
    Object? raw, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final int? parsed = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (parsed == null) return fallback;
    return parsed.clamp(min, max);
  }
}
