import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rider_orders/data/vehicle_options.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_art_catalog.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_category.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';

ServiceType _service(String code, {List<String> variants = const <String>[]}) {
  return ServiceType(
    id: code,
    code: code,
    name: code,
    icon: 'directions_car',
    baseFare: 10,
    perKm: 3,
    perMin: 0,
    minFare: 15,
    variants: variants,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await ServiceArtCatalog.load();
  });

  tearDown(VehicleOptionsSettings.debugReset);

  test('a class row becomes a card, and its name comes from the row', () {
    expect(ServiceArtCatalog.isReady, isTrue,
        reason: 'the shared catalogue asset must load for this test to mean anything');

    // The rows a captain is matched against, exactly as `service_vehicle_types`
    // returns them for the inside-city scope.
    VehicleOptionsSettings.debugOverride(
      classKeysByScope: <String, List<String>>{
        'inside_city': <String>['scooter', 'private'],
      },
      classNameByKey: <String, String>{
        'scooter': 'موتوسيكل',
        'private': 'ملاكي',
      },
    );

    // The service row itself carries no variants: the select stopped asking for
    // the column when the class rows became the truth. The cards must come from
    // the rows anyway - that was the regression.
    final List<ServiceCategory> categories =
        buildServiceCategories(<ServiceType>[_service('inside_city')]);
    final ServiceCategory inside =
        categories.firstWhere((ServiceCategory c) => c.code == 'inside_city');

    expect(
      inside.items.map((ServiceMenuItem i) => i.label).toList(),
      containsAll(<String>['موتوسيكل', 'ملاكي']),
    );
  });

  test('with no rows yet, the service list still offers its classes', () {
    final List<ServiceCategory> categories = buildServiceCategories(
      <ServiceType>[
        _service('inside_city', variants: <String>['موتوسيكل']),
      ],
    );
    final ServiceCategory inside =
        categories.firstWhere((ServiceCategory c) => c.code == 'inside_city');

    expect(
      inside.items.map((ServiceMenuItem i) => i.label).toList(),
      contains('موتوسيكل'),
      reason: 'a device with no class rows must not lose its cards',
    );
  });
}
