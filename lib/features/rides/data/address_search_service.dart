/// Address search service using Nominatim (OpenStreetMap).
/// Supports countryCodes: ['eg'] and language: 'ar'.
/// Debounce 800ms. User-Agent: TawsilaApp/1.0.
library tawsellni.features.rides.data.address_search_service;

import 'package:osm_nominatim/osm_nominatim.dart';

import '../../../core/observability/app_logger.dart';
import '../../../core/observability/client_error_log.dart';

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
  /// Where the lookups go. Swappable at runtime on purpose: the public
  /// Nominatim asks that an app be able to move to another service **without a
  /// software update**, so the host is a setting the panel can publish
  /// (`booking_rules.geocoder_host`) rather than a string compiled into the app.
  static const String defaultHost = 'nominatim.openstreetmap.org';
  static String host = defaultHost;

  /// Points `host` at another service, or back at the default when empty.
  static void configure({String? host}) {
    final String next = (host ?? '').trim();
    AddressSearchService.host = next.isEmpty ? defaultHost : next;
  }

  /// The public server asks for a User-Agent that identifies the application,
  /// and refuses stock library agents. This one names the app and carries a URL
  /// that reaches its owner — per app, not per user, which is what the policy
  /// asks for and what keeps the string stable across installs.
  static const String userAgent =
      'TawsilaApp/1.0 (+https://github.com/popamramr2002-design/tawsellni)';

  /// How many lookups in a row may fail before this session stops asking.
  static const int _failuresBeforeBackoff = 3;
  static const Duration _backoff = Duration(minutes: 10);
  static const int _cacheLimit = 300;

  /// Answers already known, keyed by the point to five decimals (about a metre).
  /// The policy is explicit that repeated identical queries are treated as a
  /// faulty client, so a building tapped twice costs one request, not two.
  static final Map<String, String?> _reverseCache = <String, String?>{};

  static int _failures = 0;
  static DateTime? _quietUntil;

  final Nominatim _nominatim = Nominatim(userAgent: userAgent);

  /// One-shot search for callers that debounce themselves (the map picker).
  Future<List<SearchResult>> searchOnce(String query) => _doSearch(query);

  /// The readable address of a point, from the same service the search box
  /// uses.
  ///
  /// The device geocoder (`geocoding`) needs Play Services on Android and a key
  /// on the web, and on the served build it answered nothing: the pin then fell
  /// back to the picker's own sentence and the customer's street field filled
  /// with «موقع على الخريطة». Nominatim needs no key and works in a browser, so
  /// this is asked first and the device geocoder is the fallback, not the other
  /// way round.
  ///
  /// Returns `null` when there is nothing to say — never a placeholder. The
  /// caller decides what to tell the person.
  Future<String?> reverseOnce(double lat, double lng) async {
    final String key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
    if (_reverseCache.containsKey(key)) return _reverseCache[key];

    final DateTime now = DateTime.now();
    if (_quietUntil != null && now.isBefore(_quietUntil!)) return null;

    try {
      final Place place = await _nominatim.reverseSearch(
        lat: lat,
        lon: lng,
        language: 'ar',
        addressDetails: true,
        zoom: 18,
        host: host,
      );
      _failures = 0;
      final String name = place.displayName.trim();
      _remember(key, name.isEmpty ? null : name);
      return name.isEmpty ? null : name;
    } catch (error, stack) {
      // A refused or blocked lookup is not the same as a point with no address,
      // and it must not look like one. It is logged, and after three in a row
      // this session stops asking for ten minutes rather than hammering a server
      // that has already said no — the device geocoder still answers, and the
      // form still tells the person when neither does.
      _failures++;
      final bool blocked = _failures >= _failuresBeforeBackoff;
      if (blocked) _quietUntil = now.add(_backoff);
      AppLogger.instance.error(
        'nominatim_reverse_failed',
        error: error,
        stack: stack,
        data: <String, Object?>{'host': host, 'failures': _failures},
      );
      // A block looks exactly like "the map could not read this address" on the
      // screen, so a complaint will never report it. This is the only signal
      // that reaches a person: `client_errors` is the table the panel's broken
      // page reads. One row per kind per session — the dedupe in ClientErrorLog
      // keeps a bad afternoon from becoming a hundred rows.
      ClientErrorLog.record(
        screen: 'address_pin',
        kind: blocked ? 'geocoder_blocked' : 'geocoder_failed',
        target: host,
        code: 'reverse',
      );
      return null;
    }
  }

  static void _remember(String key, String? value) {
    if (_reverseCache.length >= _cacheLimit) _reverseCache.clear();
    _reverseCache[key] = value;
  }

  Future<List<SearchResult>> _doSearch(String query) async {
    try {
      final places = await _nominatim.searchByName(
        host: host,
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

}