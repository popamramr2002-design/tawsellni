import 'package:latlong2/latlong.dart';
import 'package:test/test.dart';
import 'package:tawsellni/core/utils/distance_calculator.dart';

void main() {
  test('distance between two points in Cairo is positive', () {
    final lat1 = 30.0444;
    final lng1 = 31.2357;
    final lat2 = 30.0500;
    final lng2 = 31.2500;
    final point1 = LatLng(lat1, lng1);
    final point2 = LatLng(lat2, lng2);
    final dist = distanceKm(point1, point2);
    expect(dist > 0, isTrue);
  });

  test('distance from Cairo center to itself is zero', () {
    final center = LatLng(30.0444, 31.2357);
    final self = distanceKm(center, center);
    expect(self, closeTo(0, 0.01));
  });

  test('distance approximate for known route', () {
    // Maadi to downtown Cairo is a couple of kilometres, not 15 km.
    final maadi = LatLng(30.0400, 31.2500);
    final downtown = LatLng(30.0444, 31.2357);
    final dist = distanceKm(maadi, downtown);
    expect(dist, greaterThan(1));
    expect(dist, lessThan(3));
  });

  test('longitude change produces distance change', () {
    final point1 = LatLng(30.0444, 31.2357);
    final point2 = LatLng(30.0444, 31.2500);
    final dist = distanceKm(point1, point2);
    expect(dist, greaterThan(1));
  });

  test('latitude change produces distance change', () {
    final point1 = LatLng(30.0444, 31.2357);
    final point2 = LatLng(30.0600, 31.2357);
    final dist = distanceKm(point1, point2);
    expect(dist, greaterThan(1));
  });
}
