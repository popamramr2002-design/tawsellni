import 'package:geocoding/geocoding.dart' as geo;
import 'package:flutter/widgets.dart' show Locale;
import 'package:geolocator/geolocator.dart';

import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../errors/app_exception.dart';
import '../utils/formatters.dart';

/// Device location + address lookup.
///
/// All failures degrade to Cairo city centre so the rider can still order
/// manually (with a clear message) instead of hitting a dead end.
class LocationService {
  const LocationService();

  static const GeoPoint cairoCenter =
      GeoPoint(lat: 30.0444, lng: 31.2357, address: 'وسط البلد، القاهرة');

  geo.Geocoding get _geocoder => geo.Geocoding(locale: const Locale('ar', 'EG'));

  Future<bool> hasPermission() async {
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return false;
    }
    return Geolocator.isLocationServiceEnabled();
  }

  /// The permission alone, without ever showing the system prompt.
  ///
  /// Throws when the permission cannot be read at all. It used to answer
  /// `false`, which every caller reads as "she refused", and that is a claim
  /// about the person that the app has no basis for: it sends someone hunting
  /// through their phone settings for a permission they already granted.
  Future<bool> isGranted() async {
    try {
      final LocationPermission permission = await Geolocator.checkPermission();
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (error, stack) {
      throw AppException.from(error, stack: stack, operation: 'location_permission_read');
    }
  }

  /// The raw permission state, without ever showing the system prompt.
  ///
  /// Throws rather than answering `denied` when the read fails; see [isGranted].
  Future<LocationPermission> permission() async {
    try {
      return await Geolocator.checkPermission();
    } catch (error, stack) {
      throw AppException.from(error, stack: stack, operation: 'location_permission_read');
    }
  }

  /// Whether the phone's location switch (GPS) is on. A granted permission is
  /// useless while this is off, and it lives on a different settings screen.
  ///
  /// Throws rather than answering `false` when the read fails: "switch your GPS
  /// on" is wrong advice for a switch that may already be on.
  Future<bool> isServiceEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (error, stack) {
      throw AppException.from(error, stack: stack, operation: 'location_switch_read');
    }
  }

  /// Permission granted *and* the GPS switch on: the only state in which a
  /// position can actually be read.
  Future<bool> isReady() async {
    if (!await isServiceEnabled()) return false;
    return isGranted();
  }

  /// Opens the app's own settings page (permissions of this app only).
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  /// Opens the *system location settings* — the screen that holds the GPS
  /// switch next to the app's location permission. The app settings page has no
  /// location switch at all, which is why riders kept landing on a page with no
  /// location option.
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  Future<GeoPoint> currentPosition() async {
    try {
      if (!await isServiceEnabled()) {
        throw const AppException(
          'خدمة الموقع (GPS) مغلقة. فعّلها من إعدادات الموقع ثم أعد المحاولة.',
          code: 'location_service_off',
        );
      }
      if (!await hasPermission()) {
        throw const AppException(
          'لم يتم منح صلاحية الموقع.',
          code: 'location_denied',
        );
      }
      final Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 12),
      );
      if (!GeoMath.coversEgypt(position.latitude, position.longitude)) {
        throw const AppException(
          'موقعك خارج نطاق الخدمة (مصر).',
          code: 'location_outside',
        );
      }
      final String address =
          await reverseGeocode(position.latitude, position.longitude);
      return GeoPoint(
        lat: position.latitude,
        lng: position.longitude,
        address: address,
      );
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  Future<String> reverseGeocode(double lat, double lng) async =>
      await reverseGeocodeOrNull(lat, lng) ?? 'موقع على الخريطة';

  /// The address for a point, or null when there is none to be had.
  ///
  /// [reverseGeocode] answers «موقع على الخريطة» when the lookup fails, which is
  /// fine for a chip on a ride screen and a lie on a form: an address field
  /// filled with a sentence that is not an address looks like an answer. This
  /// variant says nothing rather than something wrong, so the caller can tell
  /// her and let her type it.
  Future<String?> reverseGeocodeOrNull(double lat, double lng) async {
    try {
      final List<geo.Placemark> placemarks =
          await _geocoder.placemarkFromCoordinates(lat, lng);
      if (placemarks.isEmpty) return null;
      final geo.Placemark place = placemarks.first;
      final List<String?> parts = <String?>[
        place.street,
        place.subLocality,
        place.locality ?? place.subAdministrativeArea,
        place.administrativeArea,
      ];
      // The same name twice in a row («الطالبية، الطالبية») reads as a mistake.
      final List<String> kept = <String>[];
      for (final String? part in parts) {
        final String value = (part ?? '').trim();
        if (value.isEmpty || kept.contains(value)) continue;
        kept.add(value);
      }
      return kept.isEmpty ? null : kept.join('، ');
    } catch (_) {
      return null;
    }
  }

  Future<List<GeoPoint>> searchAddress(String query) async {
    if (query.trim().length < 3) return const <GeoPoint>[];
    try {
      final List<geo.Location> results =
          await _geocoder.locationFromAddress(query);
      return results
          .map((geo.Location l) => GeoPoint(
                lat: l.latitude,
                lng: l.longitude,
                address: query,
              ))
          .toList();
    } catch (_) {
      return const <GeoPoint>[];
    }
  }
}

/// Distance helpers shared by captain feed and rider confirmation.
double distanceBetween(GeoPoint a, GeoPoint b) =>
    GeoMath.roadKm(a.lat, a.lng, b.lat, b.lng);
