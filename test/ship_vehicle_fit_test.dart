import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/shipping/domain/ship_vehicle_fit.dart';

/// The rule he stated: «مش من الطبيعي إني طالب موتوسيكل يظهر لسيارة».
void main() {
  group('a parcel and the vehicle that would carry it', () {
    test('a motorcycle parcel is not offered to a car', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: 'private'),
        isFalse,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: 'van'),
        isFalse,
      );
    });

    test('a motorcycle parcel is offered to a two-wheeler', () {
      for (final String vehicle in <String>['scooter', 'tricycle', 'fine']) {
        expect(
          shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: vehicle),
          isTrue,
          reason: vehicle,
        );
        expect(
          shipmentFitsVehicle(shipmentVehicleKey: 'bike', activeVehicleType: vehicle),
          isTrue,
          reason: vehicle,
        );
      }
    });

    test('a car parcel is not offered to a two-wheeler', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'car', activeVehicleType: 'scooter'),
        isFalse,
      );
    });

    test('a car parcel is offered to anything that is not a two-wheeler', () {
      for (final String vehicle in <String>['private', 'van', 'quarter_ton', 'half_ton']) {
        expect(
          shipmentFitsVehicle(shipmentVehicleKey: 'car', activeVehicleType: vehicle),
          isTrue,
          reason: vehicle,
        );
      }
    });
  });

  group('what never removes a card', () {
    test('a parcel that named no vehicle stays on every board', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: '', activeVehicleType: 'scooter'),
        isTrue,
      );
    });

    test('no active vehicle means no filter', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: null),
        isTrue,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: ''),
        isTrue,
      );
    });

    test('a class outside the catalogue stays, on every board', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'future_van', activeVehicleType: 'scooter'),
        isTrue,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'future_van', activeVehicleType: 'private'),
        isTrue,
      );
    });

    test('a vehicle type this rule does not classify keeps every heavy class', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'half_ton', activeVehicleType: 'bus'),
        isTrue,
      );
    });
  });
}
