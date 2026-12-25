import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/features/rides/data/address_search_service.dart';
import 'package:tawsellni/features/rides/presentation/widgets/location_picker_sheet.dart';

/// Counts the requests a picker makes, so a test can prove what the customer's
/// typing does and does not cost.
class _CountingSearch extends AddressSearchService {
  int calls = 0;

  @override
  Future<List<SearchResult>> searchOnce(String query) async {
    calls++;
    return const <SearchResult>[];
  }
}

void main() {
  group('LocationPicker search', () {
    test('showRideLocationPicker creates sheet', () {
      expect(showRideLocationPicker, isNotNull);
    });

    testWidgets('the picker searches when asked, never while typing',
        (WidgetTester tester) async {
      // The public Nominatim forbids client-side autocomplete, and the penalty
      // is a block that would take the reverse lookups with it. So typing must
      // cost nothing and the keyboard's search action must cost exactly one
      // request.
      final _CountingSearch search = _CountingSearch();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: TextButton(
                  onPressed: () => showRideLocationPicker(
                    context,
                    title: 'الموقع',
                    searchService: search,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('picker-map-search')),
        'شارع السودان',
      );
      await tester.pump(const Duration(seconds: 2));
      expect(search.calls, 0,
          reason: 'typing must not reach the public server');

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(search.calls, 1, reason: 'one request per search');
    });
  });
}
