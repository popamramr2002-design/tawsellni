import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;

/// What the server says one delivery costs.
///
/// `delivery_quote` answers the whole question — which region priced it, or how
/// far it is and what that distance costs — so the cart never computes a fee.
/// Two rules the rest of the app leans on:
///
///  * [byZone] means a region covers the point and [fee] is its fixed fee.
///  * [beyondMax] means the point is real and priced, but past the ceiling the
///    panel set. The server still answers; the client is what refuses, and it
///    refuses with the distance and the limit in the message.
class DeliveryQuote {
  const DeliveryQuote({
    required this.pricedBy,
    required this.fee,
    this.zoneName,
    this.distanceKm,
    this.minutes,
    this.maxKm,
    this.beyondMax = false,
  });

  /// `zone` or `distance`.
  final String pricedBy;

  final double fee;

  /// The covering region's name, when [byZone].
  final String? zoneName;

  /// Straight-line kilometres, when [byDistance].
  final double? distanceKm;

  /// Minutes at the panel's average speed, when [byDistance].
  final int? minutes;

  /// The ceiling the panel set, when [byDistance].
  final double? maxKm;

  /// Past [maxKm]: priced, but not delivered.
  final bool beyondMax;

  bool get byZone => pricedBy == 'zone';

  bool get byDistance => pricedBy == 'distance';

  /// An address with no pin: the server keeps the old flat fee so an order the
  /// app already accepted is never refused. Rendered as an ordinary fee.
  bool get byFallback => pricedBy == 'fallback';

  factory DeliveryQuote.fromMap(Map<String, dynamic> map) => DeliveryQuote(
        pricedBy: '${map['priced_by'] ?? ''}',
        fee: _num(map['fee']) ?? 0,
        zoneName: map['zone']?.toString(),
        distanceKm: _num(map['distance_km']),
        minutes: _num(map['minutes'])?.round(),
        maxKm: _num(map['max_km']),
        beyondMax: map['beyond_max'] == true,
      );

  static double? _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }
}

/// Calls the server's `delivery_quote` and hands back its answer.
///
/// طازة sends two arguments — the delivery point — and the server picks the
/// nearest region centre as the source. A kitchen order sends four, with the
/// kitchen's own pin as the source. The cart never prices a delivery itself:
/// one source, so the number it shows is the number the receipt carries.
class DeliveryQuotes {
  const DeliveryQuotes._();

  /// The quote for [point], or `null` where there is no server to ask (the demo
  /// and offline builds). A call that fails throws: a cart that cannot price
  /// says so rather than quietly charging something else.
  static Future<DeliveryQuote?> fetch(
    GeoPoint point, {
    GeoPoint? source,
  }) async {
    if (!AppConfig.hasSupabase) return null;
    if (!point.isValid) return null;
    final Map<String, dynamic> params = <String, dynamic>{
      'p_lat': point.lat,
      'p_lng': point.lng,
      if (source != null && source.isValid) ...<String, dynamic>{
        'p_source_lat': source.lat,
        'p_source_lng': source.lng,
      },
    };
    final dynamic result = await Supabase.instance.client
        .rpc('delivery_quote', params: params);
    final Map<String, dynamic> row = result is List && result.isNotEmpty
        ? Map<String, dynamic>.from(result.first as Map)
        : Map<String, dynamic>.from(result as Map);
    return DeliveryQuote.fromMap(row);
  }
}
