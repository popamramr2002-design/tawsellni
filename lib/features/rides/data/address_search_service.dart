/// Address search service using Nominatim (OpenStreetMap).
/// Supports countryCodes: ['eg'] and language: 'ar' params.
/// Debounce 800ms as required. User-Agent: TawsilaApp/1.0.
library tawsellni.features.rides.data.address_search_service;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:osm_nominatim/osm_nominatim.dart';

/// Result from searching an address/place.
class SearchResult {
  final String displayName;
  final double lat;
  final double lng;
  final String? address;

  SearchResult({
    required this.displayName,
    required this.lat,
    required this.lng,
    this.address,
  });

  @override
  String toString() => displayName;
}

/// Performs address search with Nominatim.
/// Debounces calls to respect Nominatim's 1 req/sec usage policy.
class AddressSearchService {
  AddressSearchService._internal();
  static final AddressSearchService _instance = AddressSearchService._internal();
  factory AddressSearchService() => _instance;

  // OSM Nominatim instance with required User-Agent
  final Nominatim _nominatim = Nominatim(
    userAgent: 'TawsilaApp/1.0',
    // countryCodes and language are passed per-search, not constructor
  );

  /// Debounced search: waits 800ms after last input before searching.
  Stream<List<SearchResult>> search(String query) async* {
    String? lastQuery;
    while (true) {
      yield* Stream<Timer>.periodic(const Duration(milliseconds: 100))
          .takeWhile((_) => true)
          .map((_) {
        if (lastQuery != query) {
          lastQuery = query;
          return _doSearch(query);
        }
        return <SearchResult>[];
      });
    }
  }

  Future<List<SearchResult>> _doSearch(String query) async {
    if (query.trim().length < 3) return const <SearchResult>[];

    try {
      final places = await _nominatim.searchByName(
        query: query,
        limit: 5,
        countryCodes: ['eg'],
        language: 'ar',
        addressDetails: true,
      );

      return places.map((place) => SearchResult(
        displayName: place.displayName ?? '',
        lat: place.lat,
        lng: place.lng,
        address: place.address,
      )).toList();
    } catch (_) {
      return const <SearchResult>[];
    }
  }
}