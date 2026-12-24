import '../domain/entities/vehicle_type.dart';

/// The vehicle catalogue as the app last read it, in memory.
///
/// Three callers cannot await a provider: an entity formatting its own type
/// (`VehicleInfo.typeLabel`), a repository labelling a parcel row, and a tile
/// built inside a list. They read this. It is empty until the first catalogue
/// read, and every reader then falls back to the key itself — never to a guess.
///
/// The legacy alias comes from the database (`vehicle_types.legacy_key`), not
/// from a list here: while a row still holds `car` or `motorcycle`, a read
/// resolves it to the surviving key, so a board is never empty for a key that
/// is merely mid-migration.
class VehicleTypeCache {
  const VehicleTypeCache._();

  static Map<String, VehicleType> _byKey = const <String, VehicleType>{};
  static Map<String, String> _byLegacy = const <String, String>{};

  /// Replaces the catalogue. Called once per read by
  /// `vehicleTypeCatalogueProvider`.
  static void apply(List<VehicleType> types) {
    _byKey = <String, VehicleType>{for (final VehicleType type in types) type.key: type};
    _byLegacy = <String, String>{
      for (final VehicleType type in types)
        if (type.legacyKey.trim().isNotEmpty) type.legacyKey.trim(): type.key,
    };
  }

  static void clear() {
    _byKey = const <String, VehicleType>{};
    _byLegacy = const <String, String>{};
  }

  static List<VehicleType> get all => _byKey.values.toList(growable: false);

  static bool get isEmpty => _byKey.isEmpty;

  /// The row for a key, following a legacy key when the row names one.
  static VehicleType? of(String key) {
    final String trimmed = key.trim();
    if (trimmed.isEmpty) return null;
    return _byKey[trimmed] ?? _byKey[_byLegacy[trimmed] ?? ''];
  }

  /// The key the catalogue uses for [key] — itself, or the surviving key when
  /// [key] is a legacy spelling.
  static String resolve(String key) => of(key)?.key ?? key.trim();

  static String labelOf(String key) => of(key)?.nameAr ?? key.trim();
}
