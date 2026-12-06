import 'package:geocoding/geocoding.dart' as geo;
import 'package:flutter/widgets.dart' show Locale;
import 'package:geolocator/geolocator.dart';

import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../errors/app_exception.dart';
import '../utils/formatters.dart';

/// How the OS answered a location-permission request.
///
/// The booking UI branches on this instead of a bare `bool` so it can offer a
/// real fix: an ordinary refusal is re-askable, a permanent one only opens the
/// system settings, and a switched-off service needs a different message.
enum LocationAccess { granted, denied, permanentlyDenied, serviceDisabled }

/// Device location + address lookup. All failures degrade to Cairo city centre so the
/// rider can still order manually (with a clear message) instead of hitting a dead end.
class LocationService {
  const LocationService();

  static const GeoPoint cairoCenter =
      GeoPoint(lat: 30.0444, lng: 31.2357, address: 'وسط البلد، القاهرة');

  geo.Geocoding get _geocoder => geo.Geocoding(locale: const Locale('ar', 'EG'));

  /// Asks for location access and reports *why* it failed, without showing UI.
  ///
  /// [sharedWidgets.locationPermissionDialog] wraps this with the dialogs
  /// (allow again / open system settings) that the rider sees.
  Future<LocationAccess> requestAccess() async {
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return LocationAccess.serviceDisabled;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.permanentlyDenied,
      LocationPermission.denied || LocationPermission.unableToDetermine => LocationAccess.denied,
    };
  }

  /// Current permission, without asking again (used after the rider returns
  /// from the system settings).
  Future<bool> isGranted() async {
    final LocationPermission permission = await Geolocator.checkPermission();
    return permission == LocationPermission.always || permission == LocationPermission.whileInUse;
  }

  Future<bool> openSettings() => Geolocator.openAppSettings();

  /// Kept for callers that only need a yes/no; it may show the OS prompt.
  Future<bool> hasPermission() async => await requestAccess() == LocationAccess.granted;

  Future<GeoPoint> currentPosition() async {
    try {
      if (!await hasPermission()) {
        throw const AppException('لم يتم منح صلاحية الموقع.', code: 'location_denied');
      }
      final Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 12),
      );
      if (!GeoMath.coversEgypt(position.latitude, position.longitude)) {
        throw const AppException('موقعك خارج نطاق الخدمة (مصر).', code: 'location_outside');
      }
      final String address = await reverseGeocode(position.latitude, position.longitude);
      return GeoPoint(lat: position.latitude, lng: position.longitude, address: address);
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  Future<String> reverseGeocode(double lat, double lng) async {
    try {
      final List<geo.Placemark> placemarks = await _geocoder.placemarkFromCoordinates(lat, lng);
      if (placemarks.isEmpty) return '$lat, $lng';
      final geo.Placemark place = placemarks.first;
      final List<String?> parts = <String?>[
        place.street,
        place.locality ?? place.subAdministrativeArea,
        place.administrativeArea,
      ];
      final String text = parts.whereType<String>().where((String s) => s.isNotEmpty).join('، ');
      return text.isEmpty ? '$lat, $lng' : text;
    } catch (_) {
      return '$lat, $lng';
    }
  }

  Future<List<GeoPoint>> searchAddress(String query) async {
    if (query.trim().length < 3) return const <GeoPoint>[];
    try {
      final List<geo.Location> results = await _geocoder.locationFromAddress(query);
      return results
          .map((geo.Location l) => GeoPoint(lat: l.latitude, lng: l.longitude, address: query))
          .toList();
    } catch (_) {
      return const <GeoPoint>[];
    }
  }
}

/// Distance helpers shared by captain feed and rider confirmation.
double distanceBetween(GeoPoint a, GeoPoint b) => GeoMath.roadKm(a.lat, a.lng, b.lat, b.lng);
