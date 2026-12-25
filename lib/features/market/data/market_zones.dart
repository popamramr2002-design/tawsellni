import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../../rider_orders/domain/entities/ride_request.dart' show GeoPoint;

/// One delivery region for طازة, defined by the admin as a centre point plus a
/// radius. A rider only sees the طازة tab when their pickup point falls inside
/// an enabled region, and the order can only be delivered inside that same
/// region — the radius is the delivery boundary, not a suggestion.
class MarketZone {
  const MarketZone({
    required this.name,
    required this.lat,
    required this.lng,
    this.radiusKm = 4,
    this.deliveryFee = defaultDeliveryFee,
    this.minOrder = defaultMinOrder,
    this.active = true,
  });

  /// What a region costs when the admin row does not say. Absent is not zero.
  static const double defaultDeliveryFee = 15;
  static const double defaultMinOrder = 50;

  final String name;
  final double lat;
  final double lng;

  /// Delivery radius around the centre, in kilometres.
  final double radiusKm;

  /// Delivery fee the rider pays inside this region.
  final double deliveryFee;

  /// Minimum basket value for this region.
  final double minOrder;

  final bool active;

  double distanceTo(GeoPoint point) =>
      GeoMath.haversineKm(lat, lng, point.lat, point.lng);

  /// Whether a delivery point is inside this region.
  bool covers(GeoPoint point) => point.isValid && distanceTo(point) <= radiusKm;

  factory MarketZone.fromMap(Map<String, dynamic> map) => MarketZone(
        name: (map['name'] ?? '').toString().trim(),
        lat: _num(map['lat']),
        lng: _num(map['lng']),
        radiusKm: _num(map['radius_km'] ?? map['radiusKm']),
        // A missing price is not a free price. A row saved without
        // `delivery_fee` keeps the model's 15, and one saved without
        // `min_order` keeps its 50, instead of selling free delivery.
        deliveryFee: _money(
          map['delivery_fee'] ?? map['deliveryFee'],
          defaultDeliveryFee,
        ),
        minOrder: _money(map['min_order'] ?? map['minOrder'], defaultMinOrder),
        active: map['active'] != false,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'name': name,
        'lat': lat,
        'lng': lng,
        'radius_km': radiusKm,
        'delivery_fee': deliveryFee,
        'min_order': minOrder,
        'active': active,
      };

  static double _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? 0;
  }

  /// A money field: an absent or unreadable value keeps [fallback] rather than
  /// collapsing to zero. Only money uses this — `lat`, `lng` and `radius_km`
  /// keep `_num`, where 0 is the "not a usable region" signal.
  static double _money(Object? raw, double fallback) {
    if (raw == null) return fallback;
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? fallback;
  }
}

/// Reads the regions the dashboard saves under `app_settings.market_zones`.
///
/// Zones are matched against the rider's pickup point, so switching the pickup
/// to a region without طازة hides the tab immediately (and a refresh re-reads
/// the admin row, no app release needed).
class MarketZones {
  const MarketZones._();

  static const String rowKey = 'market_zones';

  /// Built-in Cairo/Giza regions used until the admin saves their own list.
  static const List<MarketZone> defaults = <MarketZone>[
    MarketZone(name: 'وسط البلد', lat: 30.0444, lng: 31.2357, radiusKm: 4.5),
    MarketZone(name: 'مدينة نصر', lat: 30.1092, lng: 31.3138, radiusKm: 5),
    MarketZone(
      name: 'مصر الجديدة',
      lat: 30.0815,
      lng: 31.2876,
      radiusKm: 3.5,
      deliveryFee: 18,
    ),
    MarketZone(
      name: 'المهندسين',
      lat: 30.0131,
      lng: 31.2089,
      radiusKm: 3.5,
      deliveryFee: 18,
    ),
    MarketZone(
      name: 'المعادي',
      lat: 29.9602,
      lng: 31.2569,
      radiusKm: 4,
      deliveryFee: 20,
      minOrder: 60,
    ),
    MarketZone(
      name: 'فيصل',
      lat: 30.0067,
      lng: 31.1746,
      radiusKm: 3.5,
      deliveryFee: 20,
      minOrder: 60,
    ),
  ];

  static List<MarketZone> _zones = defaults;

  /// Every region as saved (including hidden ones), for the admin/testing.
  static List<MarketZone> get all => List<MarketZone>.unmodifiable(_zones);

  /// Regions currently offered to riders.
  static List<MarketZone> get activeZones =>
      _zones.where((MarketZone zone) => zone.active).toList();

  /// Names of the enabled regions, for the «غير متاحة في منطقتك» message.
  static String get activeNames =>
      activeZones.map((MarketZone zone) => zone.name).join(' • ');

  /// The enabled region that contains [point], or `null` when طازة is not
  /// offered there. When two regions overlap, the closest centre wins.
  static MarketZone? zoneFor(GeoPoint? point) {
    if (point == null || !point.isValid) return null;
    MarketZone? best;
    double bestDistance = double.infinity;
    for (final MarketZone zone in activeZones) {
      if (!zone.covers(point)) continue;
      final double distance = zone.distanceTo(point);
      if (distance < bestDistance) {
        best = zone;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// The enabled region closest to [point], whether or not it contains it.
  ///
  /// Outside every region the customer is still served by the nearest one: the
  /// server measures the distance from that region's centre and the fee follows
  /// it, so its minimum basket is the one that applies. Using the nearest region
  /// is what keeps the fee basis and the minimum from disagreeing.
  static MarketZone? nearest(GeoPoint? point) {
    if (point == null || !point.isValid) return null;
    MarketZone? best;
    double bestDistance = double.infinity;
    for (final MarketZone zone in activeZones) {
      final double distance = zone.distanceTo(point);
      if (distance < bestDistance) {
        best = zone;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Whether طازة can be ordered at [point].
  static bool isAvailableAt(GeoPoint? point) => zoneFor(point) != null;

  /// The delivery fee of the region that covers [point].
  ///
  /// Priced from the covering region, not from the first region in the list:
  /// taking the first one charged every order the fee of whichever row the
  /// panel saved first, so the 18 and 20 regions were charged 15. When no
  /// region covers the point the first active region's fee is kept, which is
  /// what checkout quoted before, and [fallback] covers an empty panel.
  ///
  /// `grocery_delivery_fee(p_lat, p_lng)` applies the same rule on the server,
  /// so the cart and the receipt agree.
  static double deliveryFeeFor(GeoPoint? point, {double fallback = 15}) {
    final MarketZone? zone = zoneFor(point);
    if (zone != null) return zone.deliveryFee;
    final List<MarketZone> active = activeZones;
    return active.isEmpty ? fallback : active.first.deliveryFee;
  }

  /// Replaces the region list in tests, mirroring what [applyRemote] loads.
  static void debugSetZones(List<MarketZone> zones) => _zones = zones;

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
      final Object? rawZones = value is Map ? value['zones'] ?? value : value;
      if (rawZones is! List) return;

      final List<MarketZone> parsed = <MarketZone>[
        for (final Object? raw in rawZones)
          if (raw is Map)
            MarketZone.fromMap(Map<String, dynamic>.from(raw)),
      ].where((MarketZone zone) => zone.name.isNotEmpty && zone.radiusKm > 0).toList();
      if (parsed.isEmpty) return;
      _zones = parsed;
    } catch (_) {
      // Missing table or offline device: keep the built-in regions.
    }
  }
}
