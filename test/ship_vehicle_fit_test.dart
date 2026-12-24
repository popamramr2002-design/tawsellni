import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/shipping/domain/ship_vehicle_fit.dart';

/// His rule: «مش عايز سائق مركبة يشوف طلب مركبة أخرى» — one request, one
/// vehicle, compared by key.
void main() {
  group('a parcel is shown to the vehicle it was booked for', () {
    test('the same key is a match', () {
      for (final String key in <String>['motorcycle', 'car', 'quarter_ton', 'half_ton']) {
        expect(
          shipmentFitsVehicle(shipmentVehicleKey: key, activeVehicleType: key),
          isTrue,
          reason: key,
        );
      }
    });

    test('any other key is not', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'motorcycle', activeVehicleType: 'private'),
        isFalse,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'car', activeVehicleType: 'quarter_ton'),
        isFalse,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'quarter_ton', activeVehicleType: 'car'),
        isFalse,
      );
    });

    test('a class the app has never seen still matches by its own key', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'reefer_van', activeVehicleType: 'reefer_van'),
        isTrue,
      );
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: 'reefer_van', activeVehicleType: 'car'),
        isFalse,
      );
    });

    test('the comparison ignores case and stray spaces', () {
      expect(
        shipmentFitsVehicle(shipmentVehicleKey: ' Car ', activeVehicleType: 'car'),
        isTrue,
      );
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
  });
}
