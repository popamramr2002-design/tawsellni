import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../format/numbers.dart';
import '../l10n/app_ar_strings.dart';
import '../utils/formatters.dart';

/// The ride tier, mirroring the `requests.tier` check constraint (migration
/// 0025): `intra` inside one neighbourhood, `inter` between neighbourhoods of
/// the same governorate, `travel` between governorates.
enum RideTier { intra, inter, travel }

extension RideTierX on RideTier {
  /// The word the rider sees, from the admin panel's `ride_zones` row.
  String get label => TierLabels.of(this);

  /// Value stored in `requests.tier`.
  String get dbValue => switch (this) {
        RideTier.intra => 'intra',
        RideTier.inter => 'inter',
        RideTier.travel => 'travel',
      };

  static RideTier fromDb(Object? value) {
    switch (value?.toString()) {
      case 'inter':
        return RideTier.inter;
      case 'travel':
        return RideTier.travel;
      default:
        return RideTier.intra;
    }
  }
}

/// The three tier words.
///
/// The admin panel owns them: `app_settings.ride_zones` (`intra_label`,
/// `inter_label`, `travel_label`), which `RideZoneSettings.applyRemote` writes
/// here at startup. The literals below are the panel's own defaults, so a device
/// that cannot read the row shows the same words the panel does. Before this
/// existed the app had its own «داخل الحي» while the panel said «داخل المدينة»,
/// and one screen showed both.
class TierLabels {
  const TierLabels._();

  static const String defaultIntra = 'داخل المدينة';
  static const String defaultInter = 'بين الأحياء';
  static const String defaultTravel = 'بين المحافظات';

  static String intra = defaultIntra;
  static String inter = defaultInter;
  static String travel = defaultTravel;

  static String of(RideTier tier) => switch (tier) {
        RideTier.intra => intra,
        RideTier.inter => inter,
        RideTier.travel => travel,
      };

  /// Applies the panel's words; an empty value keeps the current one.
  static void apply({String? intra, String? inter, String? travel}) {
    TierLabels.intra = _clean(intra, TierLabels.intra);
    TierLabels.inter = _clean(inter, TierLabels.inter);
    TierLabels.travel = _clean(travel, TierLabels.travel);
  }

  static void reset() {
    intra = defaultIntra;
    inter = defaultInter;
    travel = defaultTravel;
  }

  static String _clean(String? value, String fallback) {
    final String text = (value ?? '').trim();
    return text.isEmpty ? fallback : text;
  }
}

/// A point plus the areas it belongs to. The ids are nullable: a device that has
/// not loaded `governorates`/`neighborhoods` yet still gets a sensible tier from
/// the distance fallback.
@immutable
class RideLocation {
  const RideLocation({
    required this.lat,
    required this.lng,
    this.governorateId,
    this.neighborhoodId,
    this.address = '',
  });

  final double lat;
  final double lng;
  final String? governorateId;
  final String? neighborhoodId;
  final String address;

  @override
  String toString() => 'RideLocation($lat, $lng, g=$governorateId, n=$neighborhoodId)';
}

/// One row of `public.linked_areas` (0025): two neighbourhoods the platform
/// treats as the same city. The pair is unordered — `(a, b)` equals `(b, a)`.
@immutable
class AreaLink {
  const AreaLink(this.areaA, this.areaB, {this.sameCity = true});

  final String areaA;
  final String areaB;
  final bool sameCity;

  bool connects(String first, String second) =>
      sameCity &&
      ((areaA == first && areaB == second) || (areaA == second && areaB == first));

  @override
  bool operator ==(Object other) =>
      other is AreaLink &&
      other.sameCity == sameCity &&
      ((other.areaA == areaA && other.areaB == areaB) ||
          (other.areaA == areaB && other.areaB == areaA));

  @override
  int get hashCode => Object.hash(sameCity, areaA, areaB) ^ Object.hash(sameCity, areaB, areaA);
}

/// Distance thresholds used only when the area ids are unknown.
///
/// The defaults (25 km / 120 km) match the app launch values; the admin can
/// change them from the dashboard (`app_settings.ride_zones`), which updates
/// these fields through `RideZoneSettings.applyRemote`.
class TierThresholds {
  const TierThresholds._();

  static double sameCityKm = 25;
  static double interCityKm = 120;
}

/// Decides the tier of a trip.
///
/// Order of the rules (first match wins):
/// 1. same neighbourhood → [RideTier.intra];
/// 2. a `linked_areas` pair with `same_city` → [RideTier.intra];
/// 3. same governorate → [RideTier.inter];
/// 4. different governorates → [RideTier.travel];
/// 5. ids unknown on either side → distance fallback
///    (≤ 25 km intra, ≤ 120 km inter, beyond that travel).
RideTier detectTier(
  RideLocation from,
  RideLocation to, {
  Set<AreaLink> links = const <AreaLink>{},
}) {
  final String? fromArea = from.neighborhoodId;
  final String? toArea = to.neighborhoodId;

  if (fromArea != null && toArea != null) {
    if (fromArea == toArea) return RideTier.intra;
    for (final AreaLink link in links) {
      if (link.connects(fromArea, toArea)) return RideTier.intra;
    }
  }

  final String? fromGovernorate = from.governorateId;
  final String? toGovernorate = to.governorateId;
  if (fromGovernorate != null && toGovernorate != null) {
    return fromGovernorate == toGovernorate ? RideTier.inter : RideTier.travel;
  }

  // One side (or both) has no area data: fall back to the great-circle distance.
  final double km = distanceKm(from, to);
  if (km <= TierThresholds.sameCityKm) return RideTier.intra;
  if (km <= TierThresholds.interCityKm) return RideTier.inter;
  return RideTier.travel;
}

/// Price multiplier applied on top of [PricingEngine] (which is untouched).
double getMultiplier(RideTier tier) => switch (tier) {
      RideTier.intra => 1.0,
      RideTier.inter => 1.4,
      RideTier.travel => 2.8,
    };

/// Human ETA copy for the trip: a range around the same estimate the fare card
/// prints, because traffic decides — but one estimate, not two.
///
/// This used to be a fixed sentence per tier («١٠–٢٠ دقيقة» for every in-city
/// trip), which put two different answers about the same ride on one screen:
/// the chip said ten to twenty while the card below it said twenty-three.
/// With [distanceKm] the chip reads ±25% of [GeoMath.estimateMinutes]; the
/// tier copy survives only for a caller with no distance yet, where there is
/// nothing to estimate.
String getEtaText(RideTier tier, {double distanceKm = 0}) {
  if (distanceKm > 0) {
    final double minutes = GeoMath.estimateMinutes(distanceKm);
    final int low = math.max(1, (minutes * 0.75).round());
    final int high = math.max(low + 1, (minutes * 1.25).round());
    // The sentence comes from the ARB, like every other one the user reads.
    // A new literal here would be a hard-coded Arabic string, and this file
    // already carries the six the tier copy needed.
    final String? template = kArabicStrings['etaRangeMinutes'];
    if (template != null) {
      return template
          .replaceAll('{low}', Numbers.number(low))
          .replaceAll('{high}', Numbers.number(high));
    }
    return '${Numbers.number(low)}–${Numbers.number(high)}';
  }
  return switch (tier) {
    RideTier.intra => '١٠–٢٠ دقيقة',
    RideTier.inter => '٤٥–٩٠ دقيقة',
    RideTier.travel => '٢–٤ ساعات',
  };
}

/// Vehicle types allowed for the tier, matching the `vehicles.type` values.
List<String> getVehicleFilter(RideTier tier) => switch (tier) {
      RideTier.intra => const <String>['private', 'scooter', 'tricycle'],
      RideTier.inter => const <String>['private', 'van'],
      RideTier.travel => const <String>['private', 'van', 'bus'],
    };

/// The ride product the rider picked: the plain booking flow (`any`), the
/// in-city product («داخل المدينة») or the outside-city product
/// («خارج المدينة»).
enum RideMode { any, intra, inter }

/// Vehicle types the booking screen offers for a mode, matching the
/// `vehicles.type` values:
///
/// * inside the city → the city fleet (ملاكي، موتوسيكل، توك توك)
/// * outside the city → the long-distance fleet (ملاكي، فان، أتوبيس)
/// * `any` (the legacy screen) → every vehicle the catalog knows
///
/// The pricing tier still comes from the route, so the fare is never guessed.
List<String> getVehicleFilterForMode(RideMode mode) {
  if (mode == RideMode.intra) {
    return const <String>['private', 'scooter', 'tricycle'];
  }
  if (mode == RideMode.inter) {
    return const <String>['private', 'van', 'bus'];
  }
  return const <String>['private', 'scooter', 'tricycle', 'van', 'bus'];
}

/// Great-circle distance in kilometres (haversine, no dependency).
double distanceKm(RideLocation from, RideLocation to) {
  const double earthRadiusKm = 6371;
  final double dLat = _radians(to.lat - from.lat);
  final double dLng = _radians(to.lng - from.lng);
  final double a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(_radians(from.lat)) *
          math.cos(_radians(to.lat)) *
          math.pow(math.sin(dLng / 2), 2);
  final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

double _radians(double degrees) => degrees * math.pi / 180;
