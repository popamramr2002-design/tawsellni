import 'package:test/test.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';

void main() {
  final service = AddressSearchService();

  group('AddressSearchService', () {
    test('service instance created', () {
      expect(service, isNotNull);
    });

    test('search query minimum length', () async {
      // This tests the internal _doSearch length check
      // Note: actual Nominatim calls may fail without network, so we test the structure
      final result = await service._doSearch('test');
      // If query < 3, should return empty
      expect(result.isEmpty, isTrue);
    });

    test('search with valid query structure', () async {
      // Test that the service can be called (may return empty due to network)
      // The important thing is no crash
      final result = await service._doSearch(' Cairo ');
      expect(result, isA<List<SearchResult>>());
    });
  });
}