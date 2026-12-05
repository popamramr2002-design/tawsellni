/// Address search service using Nominatim (OpenStreetMap).
/// Supports countryCodes: ['eg'] and language: 'ar'.
/// Debounce 800ms. User-Agent: TawsilaApp/1.0.
library tawsellni.features.rides.data.address_search_service;

import 'dart:async';

import 'package:osm_nominatim/osm_nominatim.dart';

class SearchResult {
  final String displayName;
  final double lat;
  final double lng;
  final String? address;

  const SearchResult({
    required this.displayName,
    required this.lat,
    required this.lng,
    this.address,
  });
}

class AddressSearchService {
  final Nominatim _nominatim = Nominatim(
    userAgent: 'TawsilaApp/1.0',
  );

  Timer? _debounce;
  final _controller = StreamController<List<SearchResult>>.broadcast();
  String _lastQuery = '';

  /// Stream of results with 800ms debounce
  Stream<List<SearchResult>> search(String query) {
    _debounce?.cancel();

    if (query.trim().length < 3) {
      _controller.add(const []);
      return _controller.stream;
    }

    _debounce = Timer(const Duration(milliseconds: 800), () async {
      if (query == _lastQuery) return;
      _lastQuery = query;
      final results = await _doSearch(query);
      if (!_controller.isClosed) {
        _controller.add(results);
      }
    });

    return _controller.stream;
  }

  /// One-shot search for callers that debounce themselves (the map picker).
  Future<List<SearchResult>> searchOnce(String query) => _doSearch(query);

  Future<List<SearchResult>> _doSearch(String query) async {
    try {
      final places = await _nominatim.searchByName(
        query: query,
        limit: 5,
        countryCodes: const ['eg'],
        language: 'ar',
        addressDetails: true,
      );

      return places.map((p) => SearchResult(
        displayName: p.displayName,
        lat: p.lat,
        lng: p.lon,
        address: p.displayName,
      )).toList();
    } catch (e) {
      return const [];
    }
  }

  void dispose() {
    _debounce?.cancel();
    _controller.close();
  }
}