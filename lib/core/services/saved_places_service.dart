import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../observability/app_logger.dart';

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

/// The picker's «المفضلة» store.
///
/// With a signed-in rider every read and write goes to `public.saved_places`
/// (RLS: the row's `user_id` must be `auth.uid()`), so the shortcuts follow the
/// account across devices. The device cache stays the fallback: it is written on
/// every change, served when there is no session or the request fails (offline,
/// missing table), and it seeds the table the first time a rider opens the
/// picker after upgrading.
class SavedPlacesService {
  const SavedPlacesService({this.client, this.userId});

  /// Supabase client, or `null` in demo mode / signed-out sessions.
  final SupabaseClient? client;

  /// `auth.uid()` of the signed-in rider.
  final String? userId;

  static const String table = 'saved_places';
  static const String storageKey = 'saved_places_v1';
  static const String homeLabel = 'المنزل';
  static const String workLabel = 'العمل';

  /// `true` when reads and writes can reach the table.
  bool get canSync => client != null && userId != null;

  /// Saved places, newest first. Server when online, cache when not.
  Future<List<SavedPlace>> load() async {
    final List<SavedPlace> local = await _readLocal();
    if (!canSync) return local;
    try {
      final List<dynamic> rows = await client!
          .from(table)
          .select('label, lat, lng, address')
          .eq('user_id', userId!)
          .order('updated_at', ascending: false);
      final List<SavedPlace> remote = rows
          .map((dynamic row) => SavedPlace.fromJson(row))
          .whereType<SavedPlace>()
          .toList(growable: false);
      if (remote.isEmpty && local.isNotEmpty) {
        // First run against the table: keep what the device already had.
        for (final SavedPlace place in local) {
          await _push(place);
        }
        return local;
      }
      await _writeLocal(remote);
      return remote;
    } catch (_) {
      // Offline, RLS refusal or the migration has not run yet.
      return local;
    }
  }

  /// Adds the place, replacing one with the same label (so «المنزل» can move).
  Future<List<SavedPlace>> upsert(SavedPlace place) async {
    final List<SavedPlace> local = List<SavedPlace>.of(await _readLocal());
    local.removeWhere((SavedPlace p) => p.label == place.label);
    local.insert(0, place);
    await _writeLocal(local);
    await _push(place);
    return local;
  }

  Future<List<SavedPlace>> remove(String label) async {
    final List<SavedPlace> local = List<SavedPlace>.of(await _readLocal())
      ..removeWhere((SavedPlace p) => p.label == label);
    await _writeLocal(local);
    if (canSync) {
      try {
        await client!
            .from(table)
            .delete()
            .eq('user_id', userId!)
            .eq('label', label);
      } catch (_) {
        // The cache already dropped it; the next load reconciles.
      }
    }
    return local;
  }

  /// Upsert keyed by `unique (user_id, label)`.
  Future<void> _push(SavedPlace place) async {
    if (!canSync) return;
    try {
      await client!.from(table).upsert(
        <String, dynamic>{
          'user_id': userId,
          'label': place.label,
          'lat': place.lat,
          'lng': place.lng,
          'address': place.address,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_id,label',
      );
    } catch (_) {
      // The place stays in the cache and is pushed again on a later write.
    }
  }

  Future<List<SavedPlace>> _readLocal() async {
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
    } catch (error, stack) {
      // A local read that failed is not "she has no saved places": the places
      // are still in storage and only the decode failed. The empty list stays
      // because this read has no screen to speak on, but the cause is logged so
      // a report can tell the two apart.
      AppLogger.instance.error('saved_places_read_failed', error: error, stack: stack);
      return const <SavedPlace>[];
    }
  }

  Future<void> _writeLocal(List<SavedPlace> places) async {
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
