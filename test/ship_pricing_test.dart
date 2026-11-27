import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';

const ShipPricingCalculator _calculator = ShipPricingCalculator();

ShipQuote _quote({
  ShipVehicle vehicle = ShipVehicleCatalog.bike,
  ShipmentSize size = ShipmentSize.small,
  double km = 10,
  RideTier tier = RideTier.intra,
  Iterable<String> addOns = const <String>[],
}) =>
    _calculator.quote(
      vehicle: vehicle,
      size: size,
      distanceKm: km,
      tier: tier,
      addOnKeys: addOns.toSet(),
    );

void main() {
  group('vehicles per tier', () {
    test('intra offers four freight vehicles', () {
      expect(ShipVehicleCatalog.forTier(RideTier.intra).map((ShipVehicle v) => v.key), <String>[
        'bike',
        'tuk_tuk',
        'quarter_ton',
        'half_ton',
      ]);
    });

    test('inter offers four heavier vehicles', () {
      expect(ShipVehicleCatalog.forTier(RideTier.inter).map((ShipVehicle v) => v.key), <String>[
        'quarter_ton',
        'half_ton',
        'dyna',
        'trailer',
      ]);
    });

    test('travel offers three long-haul vehicles', () {
      final List<ShipVehicle> vehicles = ShipVehicleCatalog.forTier(RideTier.travel);
      expect(vehicles.length, 3);
      expect(vehicles.map((ShipVehicle v) => v.key), <String>['half_ton', 'dyna', 'trailer']);
    });

    test('every key resolves through byKey', () {
      for (final ShipVehicle vehicle in ShipVehicleCatalog.forTier(RideTier.intra)) {
        expect(ShipVehicleCatalog.byKey(vehicle.key), isNotNull);
      }
    });
  });

  group('quote lines', () {
    test('distance fare is base plus per-km', () {
      final ShipQuote quote = _quote();
      expect(quote.distanceFee, 12 + 3.5 * 10);
    });

    test('package size adds its surcharge', () {
      final ShipQuote document = _quote(size: ShipmentSize.document);
      final ShipQuote large = _quote(size: ShipmentSize.large);
      expect(large.base - document.base, 35);
    });

    test('base is size fee plus distance fee', () {
      final ShipQuote quote = _quote(size: ShipmentSize.medium);
      expect(quote.base, quote.sizeFee + quote.distanceFee);
      expect(quote.sizeFee, 15);
    });

    test('tier multiplier comes from the Step 5 table', () {
      final ShipQuote intra = _quote();
      final ShipQuote inter = _quote(tier: RideTier.inter);
      final ShipQuote travel = _quote(tier: RideTier.travel);
      expect(intra.tierMultiplier, 1.0);
      expect(inter.tierMultiplier, 1.4);
      expect(travel.tierMultiplier, 2.8);
      expect(travel.base * 2.8, greaterThan(inter.base * 1.4));
    });

    test('insurance adds its flat fifteen pounds', () {
      final ShipQuote plain = _quote();
      final ShipQuote insured = _quote(addOns: <String>['insurance']);
      expect(insured.addOnsFee, 15);
      expect(insured.total - plain.total, 15);
    });

    test('proof of delivery adds five pounds', () {
      expect(_quote(addOns: <String>['proof']).addOnsFee, 5);
    });

    test('cooling adds forty pounds', () {
      expect(_quote(addOns: <String>['cooling']).addOnsFee, 40);
    });

    test('cash on delivery charges one percent on inter freight', () {
      final ShipQuote plain = _quote(tier: RideTier.inter);
      final ShipQuote cod = _quote(tier: RideTier.inter, addOns: <String>['cod']);
      expect(cod.codFee, closeTo(plain.base * 1.4 * 0.01, 0.011));
    });

    test('cash on delivery is ignored on an intra parcel', () {
      final ShipQuote quote = _quote(addOns: <String>['cod']);
      expect(quote.codFee, 0);
      expect(quote.addOnsFee, 0);
    });

    test('express is charged only inside the city', () {
      expect(_quote(addOns: <String>['express']).addOnsFee, 25);
      expect(_quote(tier: RideTier.inter, addOns: <String>['express']).addOnsFee, 0);
    });

    test('unknown add-on keys are ignored', () {
      final ShipQuote quote = _quote(addOns: <String>['teleport']);
      expect(quote.addOnsFee, 0);
      expect(quote.total, _quote().total);
    });

    test('the quote echoes only known keys', () {
      final ShipQuote quote = _quote(addOns: <String>['insurance', 'teleport']);
      expect(quote.addOnKeys, <String>['insurance']);
    });

    test('service fee is part of the total', () {
      final ShipQuote quote = _quote();
      expect(quote.serviceFee, 5);
      expect(quote.total, greaterThanOrEqualTo(quote.base + quote.serviceFee));
    });

    test('total is rounded up to the whole pound', () {
      final ShipQuote quote = _quote(km: 3.77, size: ShipmentSize.document);
      expect(quote.total, quote.total.ceilToDouble());
    });

    test('a zero-distance quote still charges the vehicle base', () {
      final ShipQuote quote = _quote(km: 0, size: ShipmentSize.document);
      expect(quote.distanceFee, 12);
      expect(quote.distanceKm, 0);
    });

    test('negative distance is clamped to zero', () {
      expect(_quote(km: -40).distanceKm, 0);
    });

    test('an insane geocode is clamped to maxKm', () {
      const ShipPricingCalculator calculator = ShipPricingCalculator(maxKm: 500);
      final ShipQuote quote = calculator.quote(
        vehicle: ShipVehicleCatalog.trailer,
        size: ShipmentSize.large,
        distanceKm: 9000,
        tier: RideTier.travel,
      );
      expect(quote.distanceKm, 500);
    });

    test('hasAddOns reflects the flat add-ons only', () {
      expect(_quote().hasAddOns, isFalse);
      expect(_quote(addOns: <String>['insurance']).hasAddOns, isTrue);
    });

    test('forShipment matches quote', () {
      final ShipQuote a = _calculator.forShipment(
        vehicle: ShipVehicleCatalog.dyna,
        size: ShipmentSize.medium,
        distanceKm: 12,
        tier: RideTier.inter,
        addOnKeys: <String>{'insurance'},
      );
      final ShipQuote b = _quote(
        vehicle: ShipVehicleCatalog.dyna,
        size: ShipmentSize.medium,
        km: 12,
        tier: RideTier.inter,
        addOns: <String>{'insurance'},
      );
      expect(a.total, b.total);
    });
  });

  group('add-on catalogue', () {
    test('insurance and proof are on by default', () {
      expect(ShipmentAddOnCatalog.defaultsFor(RideTier.intra), <String>{'insurance', 'proof'});
    });

    test('intra offers insurance, express, proof and cooling', () {
      expect(
        ShipmentAddOnCatalog.forTier(RideTier.intra).map((ShipmentAddOn a) => a.key),
        <String>['insurance', 'express', 'proof', 'cooling'],
      );
    });

    test('inter adds cash on delivery and drops express', () {
      expect(
        ShipmentAddOnCatalog.forTier(RideTier.inter).map((ShipmentAddOn a) => a.key),
        <String>['insurance', 'proof', 'cooling', 'cod'],
      );
    });

    test('unknown keys return null', () {
      expect(ShipmentAddOnCatalog.byKey('nope'), isNull);
    });
  });

  group('sizes', () {
    test('surcharges grow with the package', () {
      expect(ShipmentSize.document.surcharge, 0);
      expect(ShipmentSize.small.surcharge, 5);
      expect(ShipmentSize.medium.surcharge, 15);
      expect(ShipmentSize.large.surcharge, 35);
    });

    test('fromDb falls back to medium', () {
      expect(ShipmentSizeX.fromDb('large'), ShipmentSize.large);
      expect(ShipmentSizeX.fromDb('giant'), ShipmentSize.medium);
      expect(ShipmentSizeX.fromDb(null), ShipmentSize.medium);
    });
  });
}
