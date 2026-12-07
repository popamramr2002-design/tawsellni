import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';

void main() {
  group('AddressSearchService', () {
    test('can be constructed and disposed', () {
      final service = AddressSearchService();
      expect(service, isNotNull);
      service.dispose();
    });

    test('SearchResult keeps the place coordinates', () {
      const result = SearchResult(
        displayName: 'شارع التحرير',
        lat: 30.04,
        lng: 31.23,
      );
      expect(result.displayName, 'شارع التحرير');
      expect(result.lat, 30.04);
      expect(result.lng, 31.23);
    });
  });
}
