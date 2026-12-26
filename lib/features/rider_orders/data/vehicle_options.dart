import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';

/// Admin-managed options for one vehicle card: whether it is offered at all and
/// the hourly fare charged when the rider picks more than one destination.
///
/// The row lives in `app_settings` under [rowKey] as
/// `{ "freight:نقل": { "visible": true, "hourly_rate": 220 } }`, which is the
/// same key used for the card's artwork (`inside_city:ملاكي`, `freight:فان` …),
/// so the dashboard edits one row per vehicle.
class VehicleOption {
  const VehicleOption({this.visible = true, this.hourlyRate = 0});

  final bool visible;
  final double hourlyRate;

  factory VehicleOption.fromMap(Map<String, dynamic> map) {
    final Object? rate = map['hourly_rate'] ?? map['hourlyRate'];
    return VehicleOption(
      visible: map['visible'] != false,
      hourlyRate: rate is num ? rate.toDouble() : double.tryParse('$rate') ?? 0,
    );
  }
}

class VehicleOptionsSettings {
  const VehicleOptionsSettings._();

  static const String rowKey = 'vehicle_options';

  static Map<String, VehicleOption> _options = const <String, VehicleOption>{};

  /// `service_types.code` -> enabled by its own switch and its parent service.
  /// Loaded with the same refresh as the vehicle options.
  static Map<String, bool> _scopeEnabled = const <String, bool>{};
  static Set<String> _activeServiceCodes = const <String>{};

  /// `service_types.variants` per scope, in the admin's order. The booking
  /// screen offers a known ride vehicle the admin listed in a scope even when
  /// the app's own fleet list did not include it there.
  static Map<String, List<String>> _variantsByScope = const <String, List<String>>{};

  /// Legacy fare rows without `service_id` still belong to a known service.
  static const Map<String, String> _serviceCodeByScope = <String, String>{
    'inside_city': 'ride',
    'intercity': 'ride',
    'freight': 'ship',
    'parcel': 'ship',
    'market': 'grocery',
    'school': 'school',
    'delivery': 'delivery_agent',
  };

  static bool _rideServiceActive() =>
      _activeServiceCodes.isEmpty ||
      _activeServiceCodes.contains('ride') ||
      _activeServiceCodes.contains('scooter');

  /// Whether one scope row is enabled. An unknown scope stays enabled, so an
  /// offline device never hides a service by accident.
  static bool isScopeEnabled(String serviceCode) =>
      _scopeEnabled[serviceCode] ?? true;

  /// The ride keys (`private`, `scooter`, `tricycle`, `van`, `bus`) the admin
  /// listed in one scope's `variants`, in the order the panel shows them.
  static List<String> rideKeysForScope(String scopeCode) {
    final List<String> names = _variantsByScope[scopeCode] ?? const <String>[];
    final List<String> out = <String>[];
    for (final String name in names) {
      final String? key = _rideKeyByLabel[_normalize(name)];
      if (key != null && !out.contains(key)) out.add(key);
    }
    return out;
  }

  /// Whether a vehicle card is offered to riders. Unknown keys stay visible, so
  /// a fresh install never hides a service by accident.
  static bool isVisible(String key) {
    final VehicleOption? option = _options[key];
    if (option != null && !option.visible) return false;
    return isScopeEnabled(key);
  }

  static String _normalize(String value) => value
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه');

  static const Map<String, String> _rideKeyByLabel = <String, String>{
    'موتوسيكل': 'scooter',
    'سكوتر': 'scooter',
    'ملاكي': 'private',
    'سيارة': 'private',
    'توك توك': 'tricycle',
    'تروسيكل': 'tricycle',
    'فان': 'van',
    'أتوبيس': 'bus',
    'اتوبيس': 'bus',
    'باص': 'bus',
  };

  /// Fallback only, for a caller that has no row in hand.
  ///
  /// The name of a class belongs to `vehicle_types.name_ar` — the row the panel
  /// edits — and this map had drifted from it: `tricycle` is «تروسيكل» in the
  /// row and was «توك توك» here, so the visibility lookup asked for
  /// `inside_city:توك توك`, a key that does not exist, and fell through to the
  /// legacy `ride:tricycle` flag. Callers pass the row's own name; this stays for
  /// older data with no row.
  static const Map<String, String> _rideLabelByKey = <String, String>{
    'scooter': 'موتوسيكل',
    'private': 'ملاكي',
    'tricycle': 'تروسيكل',
    'van': 'فان',
    'bus': 'أتوبيس',
  };

  /// Whether a vehicle variant is offered for one service scope.
  ///
  /// `serviceCode:variant` in `vehicle_options` is the single source of truth
  /// for the admin and the app. `ride:<key>` is only a fallback for older data
  /// that has no scope flag yet.
  static bool isVehicleVisible(String serviceCode, String variant) {
    if (!isScopeEnabled(serviceCode)) return false;
    final VehicleOption? scopeOption = _options['$serviceCode:$variant'];
    if (scopeOption != null) return scopeOption.visible;
    if (serviceCode != 'inside_city' && serviceCode != 'intercity') return true;
    final String? rideKey = _rideKeyByLabel[_normalize(variant)];
    if (rideKey == null) return true;
    return _options['ride:$rideKey']?.visible ?? true;
  }

  /// Visibility of a booking-screen vehicle for one ride mode. «داخل المدينة»
  /// reads `inside_city`, «خارج المدينة» reads `intercity`, and `any` shows a
  /// vehicle that is visible in either scope (or in the legacy ride flag).
  static bool isRideVehicleVisible(String mode, String vehicleKey, {String? label}) {
    // Hiding the ride service or both ride scopes removes every booking card.
    if (!_rideServiceActive()) return false;
    // The row's name wins: it is what the panel shows and what the option keys
    // are written with. The map is only for a caller with no row in hand.
    final String? fromRow = (label ?? '').trim().isEmpty ? null : label!.trim();
    final String? resolvedLabel = fromRow ?? _rideLabelByKey[vehicleKey];
    if (resolvedLabel == null) return isVisible('ride:$vehicleKey');
    if (mode == 'intra') return isVehicleVisible('inside_city', resolvedLabel);
    if (mode == 'inter') return isVehicleVisible('intercity', resolvedLabel);
    final VehicleOption? inside = _options['inside_city:$resolvedLabel'];
    final VehicleOption? inter = _options['intercity:$resolvedLabel'];
    if (inside == null && inter == null) return isVisible('ride:$vehicleKey');
    final bool insideVisible =
        isScopeEnabled('inside_city') && (inside?.visible ?? false);
    final bool interVisible =
        isScopeEnabled('intercity') && (inter?.visible ?? false);
    return insideVisible || interVisible;
  }

  /// Admin hourly fare for this vehicle, or `null` when not configured.
  static double? hourlyRateFor(String key) {
    final VehicleOption? option = _options[key];
    if (option == null || option.hourlyRate <= 0) return null;
    return option.hourlyRate;
  }

  static Map<String, VehicleOption> get all => _options;

  /// Re-reads the admin rows; called at startup and on pull-to-refresh.
  ///
  /// Visibility needs three rows: the vehicle flag, the scope row
  /// (`service_types.active`) and its parent service (`services.active`). They
  /// are read together so the app applies exactly the decision made in the
  /// service workspace.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    final SupabaseClient client = Supabase.instance.client;

    try {
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      final Object? value = row?['value'];
      if (value is Map) {
        final Map<String, VehicleOption> parsed = <String, VehicleOption>{};
        value.forEach((Object? key, Object? raw) {
          if (key == null || raw is! Map) return;
          parsed[key.toString()] = VehicleOption.fromMap(
            Map<String, dynamic>.from(raw),
          );
        });
        _options = parsed;
      }
    } catch (_) {
      // A missing table or an offline device must never block startup.
    }

    try {
      final List<dynamic> services = await client
          .from('services')
          .select('id, code, active');
      final List<dynamic> scopes = await client
          .from('service_types')
          .select('code, active, service_id, variants');

      final Set<String> activeCodes = <String>{};
      final Map<String, bool> activeById = <String, bool>{};
      for (final dynamic raw in services) {
        if (raw is! Map) continue;
        final String code = (raw['code'] ?? '').toString();
        final String id = (raw['id'] ?? '').toString();
        final bool enabled = raw['active'] != false;
        if (id.isNotEmpty) activeById[id] = enabled;
        if (code.isNotEmpty && enabled) activeCodes.add(code);
      }

      final Map<String, bool> enabledScopes = <String, bool>{};
      final Map<String, List<String>> variantsByScope = <String, List<String>>{};
      final bool hasServices = services.isNotEmpty;
      for (final dynamic raw in scopes) {
        if (raw is! Map) continue;
        final String code = (raw['code'] ?? '').toString();
        if (code.isEmpty) continue;
        final String parentId = (raw['service_id'] ?? '').toString();
        final String? parentCode = _serviceCodeByScope[code];
        bool parentActive = true;
        if (hasServices) {
          if (parentId.isNotEmpty && activeById.containsKey(parentId)) {
            parentActive = activeById[parentId]!;
          } else if (parentCode != null) {
            parentActive = parentCode == 'ride'
                ? activeCodes.contains('ride') || activeCodes.contains('scooter')
                : activeCodes.contains(parentCode);
          }
        }
        enabledScopes[code] = raw['active'] != false && parentActive;
        final Object? variants = raw['variants'];
        if (variants is List) {
          variantsByScope[code] =
              variants.map((Object? item) => item?.toString() ?? '').toList(growable: false);
        }
      }

      _activeServiceCodes = activeCodes;
      _scopeEnabled = enabledScopes;
      _variantsByScope = variantsByScope;
    } catch (_) {
      // Service rows are optional; the vehicle flag alone still works.
    }
  }

  /// Test-only override of the cached admin decisions, so a widget test can
  /// prove that a vehicle hidden on the service page disappears from the
  /// booking screen without a live backend.
  @visibleForTesting
  static void debugOverride({
    Map<String, VehicleOption>? options,
    Map<String, bool>? scopeEnabled,
    Set<String>? activeServiceCodes,
    Map<String, List<String>>? variantsByScope,
  }) {
    if (options != null) {
      _options = Map<String, VehicleOption>.from(options);
    }
    if (scopeEnabled != null) {
      _scopeEnabled = Map<String, bool>.from(scopeEnabled);
    }
    if (activeServiceCodes != null) {
      _activeServiceCodes = Set<String>.from(activeServiceCodes);
    }
    if (variantsByScope != null) {
      _variantsByScope = <String, List<String>>{
        for (final MapEntry<String, List<String>> entry in variantsByScope.entries)
          entry.key: List<String>.from(entry.value),
      };
    }
  }

  /// Test-only reset of the cached admin decisions.
  @visibleForTesting
  static void debugReset() {
    _options = const <String, VehicleOption>{};
    _scopeEnabled = const <String, bool>{};
    _activeServiceCodes = const <String>{};
    _variantsByScope = const <String, List<String>>{};
  }
}
