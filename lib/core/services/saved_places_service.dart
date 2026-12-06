import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A place the rider reuses: «المنزل»، «العمل» or anything they add.
class SavedPlace {
  const SavedPlace({
    required this.label,
    required this.lat,
    required this.lng,
    required this.address,
  });

  final String label;
  final double lat;
  final double lng;
  final String address;

  String get title => address.isEmpty ? label : label;

  Map<String, Object?> toJson() => <String, Object?>{
        'label': label,
        'lat': lat,
        'lng': lng,
        'address': address,
      };

  static SavedPlace? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? label = raw['label'];
    final Object? lat = raw['lat'];
    final Object? lng = raw['lng'];
    if (label is! String || lat is! num || lng is! num) return null;
    return SavedPlace(
      label: label,
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      address: (raw['address'] as String?) ?? '',
    );
  }
}

/// Local-first store for the picker's «المفضلة» section.
///
/// The device is the source of truth here so the shortcuts work offline and
/// before sign-in; the `saved_places` table (see
/// `supabase/migrations/20261206_saved_places.sql`) mirrors the same shape for
/// server-side sync.
class SavedPlacesService {
  const SavedPlacesService();

  static const String storageKey = 'saved_places_v1';
  static const String homeLabel = 'المنزل';
  static const String workLabel = 'العمل';

  Future<List<SavedPlace>> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return const <SavedPlace>[];
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <SavedPlace>[];
      return decoded
          .map(SavedPlace.fromJson)
          .whereType<SavedPlace>()
          .toList(growable: false);
    } catch (_) {
      return const <SavedPlace>[];
    }
  }

  /// Adds the place, replacing one with the same label (so «المنزل» can move).
  Future<List<SavedPlace>> upsert(SavedPlace place) async {
    final List<SavedPlace> places = List<SavedPlace>.of(await load());
    places.removeWhere((SavedPlace p) => p.label == place.label);
    places.insert(0, place);
    await _write(places);
    return places;
  }

  Future<List<SavedPlace>> remove(String label) async {
    final List<SavedPlace> places = List<SavedPlace>.of(await load())
      ..removeWhere((SavedPlace p) => p.label == label);
    await _write(places);
    return places;
  }

  Future<void> _write(List<SavedPlace> places) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode(places.map((SavedPlace p) => p.toJson()).toList(growable: false)),
      );
    } catch (_) {
      // Preferences are a convenience; never block the picker on a write.
    }
  }
}
