import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/features/rider_orders/data/service_fares.dart';
import 'package:tawsellni/features/shipping/domain/entities/shipment_models.dart';
import 'package:tawsellni/features/shipping/domain/ship_pricing.dart';
import 'package:tawsellni/features/vehicles/domain/entities/vehicle_type.dart';

const ShipPricingCalculator _calculator = ShipPricingCalculator();

/// The old «دراجة» card, built here rather than read from a catalogue: the
/// calculator is what this file tests, and the catalogue now lives in the
/// database.
final ShipVehicle _bike = ShipVehicle(
  key: 'bike',
  label: 'دراجة',
  description: 'مستندات وأكياس صغيرة داخل الحي',
  icon: shipVehicleIcon('pedal_bike_rounded'),
  baseFare: 12,
  perKm: 3.5,
  maxWeightKg: 5,
);

/// The old «تريلا» and «دينا» cards, as literals for the same reason.
final ShipVehicle _trailer = ShipVehicle(
  key: 'trailer',
  label: 'تريلا',
  description: '',
  icon: shipVehicleIcon('fire_truck_rounded'),
  baseFare: 120,
  perKm: 22,
  maxWeightKg: 20000,
);

final ShipVehicle _dyna = ShipVehicle(
  key: 'dyna',
  label: 'دينا',
  description: '',
  icon: shipVehicleIcon('fire_truck_rounded'),
  baseFare: 70,
  perKm: 15,
  maxWeightKg: 3000,
);

ShipQuote _quote({
  ShipVehicle? vehicle,
  ShipmentSize size = ShipmentSize.small,
  double km = 10,
  RideTier tier = RideTier.intra,
  Iterable<String> addOns = const <String>[],
}) =>
    _calculator.quote(
      vehicle: vehicle ?? _bike,
      size: size,
      distanceKm: km,
      tier: tier,
      addOnKeys: addOns.toSet(),
    );

void main() {
  group('the service floor (min_fare)', () {
    ShipVehicle withMinFare(double base, double perKm, double minFare) =>
        ShipVehicle(
          key: 'van',
          label: 'فان',
          description: '',
          icon: shipVehicleIcon('airport_shuttle_rounded'),
          baseFare: base,
          perKm: perKm,
          maxWeightKg: 500,
          minFare: minFare,
        );

    test('a fare under the floor comes out at the floor, on its own line', () {
      final ShipQuote quote = _calculator.quote(
        vehicle: withMinFare(10, 0, 150),
        size: ShipmentSize.document,
        distanceKm: 1,
        tier: RideTier.intra,
      );
      expect(quote.minimumTopUp, greaterThan(0));
      expect(quote.base + quote.minimumTopUp, greaterThanOrEqualTo(150));
      // The floor is fare-level: the service fee still sits on top of it.
      expect(quote.total, greaterThanOrEqualTo(150 + quote.serviceFee));
    });

    test('a fare above the floor is left alone', () {
      final ShipQuote quote = _calculator.quote(
        vehicle: withMinFare(400, 10, 150),
        size: ShipmentSize.document,
        distanceKm: 5,
        tier: RideTier.intra,
      );
      expect(quote.minimumTopUp, 0);
    });

    test('a class row with no fare takes the service price', () {
      final ShipVehicle vehicle = ShipVehicle.fromServiceVehicle(
        ServiceVehicleType(
          serviceTypeId: 'freight',
          vehicleType: VehicleType(
              key: 'quarter_ton', nameAr: 'ربع نقل', icon: 'local_shipping_rounded'),
        ),
        scopeFare: const ServiceFare(baseFare: 40, perKm: 11, minFare: 150),
      );
      expect(vehicle.priced, isTrue);
      expect(vehicle.baseFare, 40);
      expect(vehicle.perKm, 11);
      expect(vehicle.minFare, 150);
    });
  });

  group('a card from a catalogue row', () {
    VehicleType type(String icon) => VehicleType(key: 'half_ton', nameAr: 'نصف نقل', icon: icon);

    test('a row with a fare is priced', () {
      final ShipVehicle vehicle = ShipVehicle.fromServiceVehicle(
        ServiceVehicleType(
          serviceTypeId: 'svc',
          vehicleType: type('local_shipping_rounded'),
          baseFare: 45,
          perKm: 11,
          minFare: 60,
        ),
      );
      expect(vehicle.priced, isTrue);
      expect(vehicle.label, 'نصف نقل');
      expect(vehicle.baseFare, 45);
      expect(vehicle.perKm, 11);
      expect(vehicle.icon, shipVehicleIcon('local_shipping_rounded'));
    });

    test('a row with no fare is not quoted', () {
      final ShipVehicle vehicle = ShipVehicle.fromServiceVehicle(
        ServiceVehicleType(serviceTypeId: 'svc', vehicleType: type('')),
      );
      expect(vehicle.priced, isFalse);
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
        vehicle: _trailer,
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
        vehicle: _dyna,
        size: ShipmentSize.medium,
        distanceKm: 12,
        tier: RideTier.inter,
        addOnKeys: <String>{'insurance'},
      );
      final ShipQuote b = _quote(
        vehicle: _dyna,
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
