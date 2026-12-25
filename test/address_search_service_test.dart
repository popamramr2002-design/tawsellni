import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';

void main() {
  group('AddressSearchService', () {
    test('can be constructed, and holds no stream to dispose', () {
      // The autocomplete stream is gone on purpose: the public Nominatim forbids
      // client-side autocomplete, so there is nothing listening to keystrokes to
      // tear down.
      final AddressSearchService service = AddressSearchService();
      expect(service, isNotNull);
      expect(AddressSearchService.host, isNotEmpty);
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
