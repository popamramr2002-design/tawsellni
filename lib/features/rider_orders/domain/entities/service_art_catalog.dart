import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

/// A primary tab and the vehicles it reveals, exactly as the admin dashboard
/// reads them from the same rules.
class ServiceArtTab {
  const ServiceArtTab({
    required this.code,
    required this.title,
    required this.icon,
    required this.art,
    this.services = const <String>[],
    this.variantSources = const <String>[],
    this.baseWhenNoVariants = false,
    this.opensMarket = false,
    this.rank = const <String, int>{},
  });

  /// Service code of the tab, and the key used for its admin artwork.
  final String code;
  final String title;

  /// Icon name offered in the dashboard for this tab.
  final String icon;

  /// Vector drawing used when no image/icon is chosen (`ServiceArtKind.name`).
  final String art;

  /// Services shown directly as cards under the tab.
  final List<String> services;

  /// Services whose `variants` become cards (`variant` → `code:variant` key).
  final List<String> variantSources;

  /// Show the tab's own service card when it has no variants yet.
  final bool baseWhenNoVariants;

  /// طازة opens the grocery market instead of creating a ride.
  final bool opensMarket;

  /// Display order of the cards, keyed by their label.
  final Map<String, int> rank;
}

/// How a vehicle label is illustrated: first rule whose term is part of the
/// label wins, both for the app drawing and for the dashboard preview icon.
class ServiceArtLabelRule {
  const ServiceArtLabelRule({required this.contains, required this.art, required this.icon});

  final List<String> contains;
  final String art;
  final String icon;
}

/// Single source of truth shared with the admin dashboard through
/// `shared/service_art_catalog.json`.
///
/// The dashboard imports that file directly to build its tabs, vehicle cards
/// and icon picker, so the keys it saves are exactly the keys the app looks up
/// (`inside_city`, `intercity:ملاكي`, `pickup` …) and the two icon lists cannot
/// drift apart. Loaded once in `main()` before the first frame.
class ServiceArtCatalog {
  const ServiceArtCatalog({
    required this.tabs,
    required this.iconNames,
    required this.labelRules,
    required this.serviceArt,
  });

  final List<ServiceArtTab> tabs;

  /// Icon names the dashboard offers; [iconData] maps them to [IconData].
  final List<String> iconNames;

  final List<ServiceArtLabelRule> labelRules;

  /// Vector drawing per service code, used when no label rule matches.
  final Map<String, String> serviceArt;

  static const String assetPath = 'shared/service_art_catalog.json';

  static const ServiceArtCatalog _empty = ServiceArtCatalog(
    tabs: <ServiceArtTab>[],
    iconNames: <String>[],
    labelRules: <ServiceArtLabelRule>[],
    serviceArt: <String, String>{},
  );

  static ServiceArtCatalog _current = _empty;
  static Object? _loadError;

  /// Loaded rules, or an empty catalog before [load] finishes.
  static ServiceArtCatalog get current => _current;

  /// Non-null when the bundled catalog could not be read or parsed, so the UI
  /// can surface the failure instead of hiding the service tabs.
  static Object? get loadError => _loadError;

  /// Whether the catalog loaded successfully with at least one tab definition.
  static bool get isReady => _loadError == null && _current.tabs.isNotEmpty;

  /// Material icons the dashboard can assign, keyed by the names offered in
  /// `shared/service_art_catalog.json`. [load] asserts the two lists match, so
  /// an icon can never be offered by the dashboard and be unknown to the app.
  static const Map<String, IconData> iconData = <String, IconData>{
    'location_city': Icons.location_city_rounded,
    'map': Icons.map_rounded,
    'local_shipping': Icons.local_shipping_rounded,
    'shopping_basket': Icons.shopping_basket_rounded,
    'two_wheeler': Icons.two_wheeler_rounded,
    'directions_car': Icons.directions_car_rounded,
    'directions_car_filled': Icons.directions_car_filled_rounded,
    'workspace_premium': Icons.workspace_premium_rounded,
    'airport_shuttle': Icons.airport_shuttle_rounded,
    'inventory_2': Icons.inventory_2_rounded,
    'electric_rickshaw': Icons.electric_rickshaw_rounded,
    'pedal_bike': Icons.pedal_bike_rounded,
    'local_taxi': Icons.local_taxi_rounded,
    'delivery_dining': Icons.delivery_dining_rounded,
    'agriculture': Icons.agriculture_rounded,
    'fire_truck': Icons.fire_truck_rounded,
  };

  static Future<void> load() async {
    _loadError = null;
    try {
      final Object? decoded = jsonDecode(await rootBundle.loadString(assetPath));
      if (decoded is! Map) {
        throw const FormatException('ملف الكتالوج ليس بالصيغة المتوقعة.');
      }
      final ServiceArtCatalog loaded =
          ServiceArtCatalog.fromJson(Map<String, dynamic>.from(decoded));
      if (loaded.tabs.isEmpty) {
        throw const FormatException('ملف الكتالوج لا يحتوي على أي تبويب.');
      }
      _current = loaded;
      assert(
        _current.iconNames.length == iconData.length &&
            _current.iconNames.toSet().containsAll(iconData.keys),
        'Keep ServiceArtCatalog.iconData in sync with $assetPath.',
      );
    } catch (error) {
      // Nothing renders the tabs from a failed read, so keep the error and let
      // the home screen show it instead of the tabs silently disappearing.
      _loadError = error;
      _current = _empty;
    }
  }

  factory ServiceArtCatalog.fromJson(Map<String, dynamic> map) {
    List<String> strings(Object? raw) =>
        raw is List ? raw.map((Object? item) => item.toString()).toList() : const <String>[];

    return ServiceArtCatalog(
      tabs: map['tabs'] is List
          ? (map['tabs'] as List<Object?>)
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> raw) {
                final Map<String, dynamic> tab = Map<String, dynamic>.from(raw);
                return ServiceArtTab(
                  code: (tab['code'] ?? '').toString(),
                  title: (tab['title'] ?? '').toString(),
                  icon: (tab['icon'] ?? '').toString(),
                  art: (tab['art'] ?? '').toString(),
                  services: strings(tab['services']),
                  variantSources: strings(tab['variantSources']),
                  baseWhenNoVariants: tab['baseWhenNoVariants'] == true,
                  opensMarket: tab['opensMarket'] == true,
                  rank: tab['rank'] is Map
                      ? (tab['rank'] as Map<Object?, Object?>).map(
                          (Object? key, Object? value) =>
                              MapEntry<String, int>(key.toString(), int.tryParse('$value') ?? 50),
                        )
                      : const <String, int>{},
                );
              })
              .where((ServiceArtTab tab) => tab.code.isNotEmpty)
              .toList()
          : const <ServiceArtTab>[],
      iconNames: map['icons'] is List
          ? (map['icons'] as List<Object?>)
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> raw) => (raw['name'] ?? '').toString())
              .where((String name) => name.isNotEmpty)
              .toList()
          : const <String>[],
      labelRules: map['labelRules'] is List
          ? (map['labelRules'] as List<Object?>)
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> raw) {
                final Map<String, dynamic> rule = Map<String, dynamic>.from(raw);
                return ServiceArtLabelRule(
                  contains: strings(rule['contains']),
                  art: (rule['art'] ?? '').toString(),
                  icon: (rule['icon'] ?? '').toString(),
                );
              })
              .toList()
          : const <ServiceArtLabelRule>[],
      serviceArt: _stringMap(map['serviceArt']),
    );
  }

  static Map<String, String> _stringMap(Object? raw) => raw is Map
      ? (raw as Map<Object?, Object?>).map(
          (Object? key, Object? value) => MapEntry<String, String>(key.toString(), value.toString()),
        )
      : const <String, String>{};

  ServiceArtTab? tabFor(String code) {
    for (final ServiceArtTab tab in tabs) {
      if (tab.code == code) return tab;
    }
    return null;
  }

  /// Drawing for a tab code, empty when the code is unknown.
  String artForCategory(String code) => tabFor(code)?.art ?? '';

  /// Drawing for a vehicle label (variant label, else service name).
  String artForLabel(String label) {
    final String value = label.toLowerCase();
    for (final ServiceArtLabelRule rule in labelRules) {
      if (rule.contains.any((String term) => value.contains(term.toLowerCase()))) {
        return rule.art;
      }
    }
    return '';
  }

  /// Drawing for a service code.
  String artForService(String code) => serviceArt[code] ?? '';
}
