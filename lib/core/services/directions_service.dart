import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../config/app_config.dart';
import '../utils/formatters.dart';

/// Result of a Google Directions / Distance-Matrix style lookup.
class RouteResult {
  const RouteResult({
    required this.distanceKm,
    required this.durationMin,
    required this.polyline,
    this.origin,
    this.destination,
  });

  final double distanceKm;
  final double durationMin;
  final List<GeoPoint> polyline;
  final GeoPoint? origin;
  final GeoPoint? destination;

  static const RouteResult empty =
      RouteResult(distanceKm: 0, durationMin: 0, polyline: <GeoPoint>[]);
}

/// Google Directions API client.
///
/// The key is injected at build time (`--dart-define=GOOGLE_MAPS_API_KEY=...`) and is a
/// restricted, public Maps SDK key — never a server secret. When no key is configured the
/// app keeps using the local haversine estimate so ordering still works offline.
class DirectionsService {
  DirectionsService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  bool get isConfigured => AppConfig.googleMapsApiKey.isNotEmpty;

  Future<RouteResult?> drivingRoute({
    required GeoPoint origin,
    required GeoPoint destination,
    List<GeoPoint> waypoints = const <GeoPoint>[],
  }) async {
    if (!isConfigured) return null;
    final String waypointParam = waypoints.isEmpty
        ? ''
        : '&waypoints=${waypoints.map((GeoPoint p) => '${p.lat},${p.lng}').join('|')}';
    final Uri uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', <String, String>{
      'origin': '${origin.lat},${origin.lng}',
      'destination': '${destination.lat},${destination.lng}',
      'mode': 'driving',
      'language': 'ar',
      'region': 'eg',
      'key': AppConfig.googleMapsApiKey,
    });
    try {
      final http.Response response = await _http
          .get(Uri.parse('$uri$waypointParam'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final Map<String, dynamic> body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['status'] != 'OK') return null;
      final List<dynamic> routes = body['routes'] as List<dynamic>? ?? <dynamic>[];
      if (routes.isEmpty) return null;
      final Map<String, dynamic> route = routes.first as Map<String, dynamic>;
      final List<dynamic> legs = route['legs'] as List<dynamic>? ?? <dynamic>[];

      double meters = 0;
      double seconds = 0;
      for (final dynamic leg in legs) {
        final Map<String, dynamic> legMap = leg as Map<String, dynamic>;
        meters += ((legMap['distance'] as Map<String, dynamic>?)?['value'] as num? ?? 0).toDouble();
        seconds += ((legMap['duration'] as Map<String, dynamic>?)?['value'] as num? ?? 0).toDouble();
      }
      final Map<String, dynamic>? overview = route['overview_polyline'] as Map<String, dynamic>?;
      final List<GeoPoint> points =
          decodePolyline(overview?['points'] as String? ?? '');
      return RouteResult(
        distanceKm: double.parse((meters / 1000).toStringAsFixed(2)),
        durationMin: double.parse((seconds / 60).toStringAsFixed(0)),
        polyline: points,
        origin: origin,
        destination: destination,
      );
    } catch (_) {
      // Any failure falls back to the local estimate; never blocks the rider.
      return null;
    }
  }

  /// Approximate distance/duration without paying for Directions (used by the captain feed).
  Future<({double km, double min})?> distanceMatrix({
    required GeoPoint origin,
    required GeoPoint destination,
  }) async {
    final RouteResult? route = await drivingRoute(origin: origin, destination: destination);
    if (route == null) return null;
    return (km: route.distanceKm, min: route.durationMin);
  }

  /// Decodes Google's encoded polyline algorithm into coordinates.
  static List<GeoPoint> decodePolyline(String encoded) {
    final List<GeoPoint> points = <GeoPoint>[];
    int index = 0;
    int lat = 0;
    int lng = 0;
    while (index < encoded.length) {
      int shift = 0;
      int result = 0;
      int byte;
      do {
        if (index >= encoded.length) break;
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        if (index >= encoded.length) break;
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(GeoPoint(lat: lat / 1e5, lng: lng / 1e5));
    }
    return points;
  }
}

/// Cached local fallback used when Directions is unavailable.
RouteResult approximateRoute(GeoPoint origin, GeoPoint destination, List<GeoPoint> stops) {
  final List<GeoPoint> points = <GeoPoint>[origin, ...stops, destination];
  double total = 0;
  for (int i = 1; i < points.length; i++) {
    total += GeoMath.roadKm(points[i - 1].lat, points[i - 1].lng, points[i].lat, points[i].lng);
  }
  return RouteResult(
    distanceKm: double.parse(total.toStringAsFixed(2)),
    durationMin: GeoMath.estimateMinutes(total),
    polyline: points,
  );
}
