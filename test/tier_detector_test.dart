import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/utils/formatters.dart';

/// Phase A — Step 5: tier rules (the SQL check constraint is `intra|inter|travel`).
void main() {
  // Cairo-ish coordinates used by the seeded areas.
  const RideLocation maadi = RideLocation(
    lat: 29.9603,
    lng: 31.2569,
    governorateId: 'cairo',
    neighborhoodId: 'maadi',
  );
  const RideLocation zamalek = RideLocation(
    lat: 30.0609,
    lng: 31.2197,
    governorateId: 'cairo',
    neighborhoodId: 'zamalek',
  );
  const RideLocation alex = RideLocation(
    lat: 31.2001,
    lng: 29.9187,
    governorateId: 'alexandria',
    neighborhoodId: 'sidi-gaber',
  );

  group('detectTier', () {
    test('the same neighbourhood is intra', () {
      expect(detectTier(maadi, maadi), RideTier.intra);
    });

    test('two neighbourhoods of one governorate are inter', () {
      expect(detectTier(maadi, zamalek), RideTier.inter);
    });

    test('two governorates are travel', () {
      expect(detectTier(maadi, alex), RideTier.travel);
    });

    test('a linked pair counts as the same city', () {
      const AreaLink link = AreaLink('maadi', 'zamalek');
      expect(detectTier(maadi, zamalek, links: <AreaLink>{link}), RideTier.intra);
      // The pair is unordered.
      expect(detectTier(zamalek, maadi, links: <AreaLink>{link}), RideTier.intra);
    });

    test('a link with same_city = false does not collapse the tier', () {
      const AreaLink notSameCity = AreaLink('maadi', 'zamalek', sameCity: false);
      expect(detectTier(maadi, zamalek, links: <AreaLink>{notSameCity}), RideTier.inter);
    });

    test('a different-governorate pair ignores an unrelated link', () {
      const AreaLink link = AreaLink('maadi', 'nasr-city');
      expect(detectTier(maadi, alex, links: <AreaLink>{link}), RideTier.travel);
    });

    test('missing ids fall back to the distance: short hop is intra', () {
      const RideLocation from = RideLocation(lat: 30.0444, lng: 31.2357);
      const RideLocation to = RideLocation(lat: 30.0600, lng: 31.2500);
      expect(detectTier(from, to), RideTier.intra);
    });

    test('missing ids: a 60 km hop is inter', () {
      const RideLocation from = RideLocation(lat: 30.0444, lng: 31.2357);
      const RideLocation to = RideLocation(lat: 30.5000, lng: 31.5000);
      expect(detectTier(from, to), RideTier.inter);
    });

    test('missing ids: Cairo → Alexandria is travel', () {
      const RideLocation from = RideLocation(lat: 30.0444, lng: 31.2357);
      const RideLocation to = RideLocation(lat: 31.2001, lng: 29.9187);
      expect(detectTier(from, to), RideTier.travel);
    });

    test('one side without a governorate still uses the neighbourhood', () {
      const RideLocation unknownGovernorate = RideLocation(
        lat: 29.96,
        lng: 31.25,
        neighborhoodId: 'maadi',
      );
      expect(detectTier(maadi, unknownGovernorate), RideTier.intra);
    });

    test('identical points without ids are intra, not an error', () {
      const RideLocation point = RideLocation(lat: 30, lng: 31);
      expect(detectTier(point, point), RideTier.intra);
    });

    test('the thresholds are documented and ordered', () {
      expect(TierThresholds.sameCityKm, lessThan(TierThresholds.interCityKm));
      expect(TierThresholds.sameCityKm, 25);
      expect(TierThresholds.interCityKm, 120);
    });
  });

  group('pricing and display', () {
    test('multipliers are 1.0 / 1.4 / 2.8', () {
      expect(getMultiplier(RideTier.intra), 1.0);
      expect(getMultiplier(RideTier.inter), 1.4);
      expect(getMultiplier(RideTier.travel), 2.8);
    });

    test('each tier has its own ETA copy', () {
      final Set<String> texts = RideTier.values.map(getEtaText).toSet();
      expect(texts.length, 3);
      for (final String text in texts) {
        expect(text.isNotEmpty, isTrue);
      }
    });

    test('vehicle filters grow with the tier', () {
      expect(getVehicleFilter(RideTier.intra), contains('scooter'));
      expect(getVehicleFilter(RideTier.inter), isNot(contains('scooter')));
      expect(getVehicleFilter(RideTier.travel), contains('bus'));
    });

    test('labels and db values round-trip', () {
      expect(RideTier.intra.dbValue, 'intra');
      expect(RideTier.inter.dbValue, 'inter');
      expect(RideTier.travel.dbValue, 'travel');
      expect(RideTierX.fromDb('travel'), RideTier.travel);
      expect(RideTierX.fromDb('nonsense'), RideTier.intra);
      expect(RideTierX.fromDb(null), RideTier.intra);
      expect(RideTier.travel.label, 'بين المحافظات');
    });
  });

  group('distance', () {
    test('Cairo → Alexandria is roughly 180 km', () {
      const RideLocation cairo = RideLocation(lat: 30.0444, lng: 31.2357);
      const RideLocation alex = RideLocation(lat: 31.2001, lng: 29.9187);
      final double km = distanceKm(cairo, alex);
      expect(km, greaterThan(160));
      expect(km, lessThan(200));
    });

    test('the distance to itself is zero', () {
      const RideLocation point = RideLocation(lat: 30, lng: 31);
      expect(distanceKm(point, point), closeTo(0, 0.0001));
    });
  });

  // The chip and the fare card used to disagree about the same trip: the chip
  // said «١٠–٢٠ دقيقة» for every in-city ride while the card said ~23 minutes.
  test('the ETA chip reads the same estimate the fare card prints', () {
    final String text = getEtaText(RideTier.intra, distanceKm: 8.5);
    expect(text, isNot(contains('١٠–٢٠')), reason: 'the fixed sentence must not survive a known distance');
    expect(text, contains('دقيقة'));
    final int low = int.parse(RegExp(r'^[0-9]+').firstMatch(text)!.group(0)!);
    final int high = int.parse(RegExp(r'[0-9]+').allMatches(text).last.group(0)!);
    final double minutes = GeoMath.estimateMinutes(8.5);
    expect(low, lessThanOrEqualTo(minutes.round()));
    expect(high, greaterThanOrEqualTo(minutes.round()));
  });
}
