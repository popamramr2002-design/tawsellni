import 'package:material_ui/material_ui.dart';

import '../../data/vehicle_options.dart';
import 'service_art_catalog.dart';
import 'service_type.dart';

/// One selectable choice inside a top-level category. It is either a service or
/// a vehicle variant of a service (e.g. «فان» inside «داخل المدينة»).
class ServiceMenuItem {
  const ServiceMenuItem({required this.label, required this.service, this.variant});

  final String label;
  final ServiceType service;
  final String? variant;

  /// Stable key used to highlight the selected choice and to look up its
  /// admin artwork (`pickup`, `intercity:ملاكي`).
  String get key => variant == null ? service.code : '${service.code}:$variant';

  /// True when the admin did not hide this choice. The scope flag
  /// (`serviceCode:variant`) is the source of truth the admin edits.
  bool get visible => variant == null
      ? VehicleOptionsSettings.isVisible(service.code)
      : VehicleOptionsSettings.isVehicleVisible(service.code, variant!);

  IconData get icon => service.iconData;
}

/// A primary tab on the rider home: داخل المدينة • خارج المدينة • الشحن والنقل • طازة.
///
/// Tapping a tab selects its base service and reveals the smaller vehicle cards
/// that belong to it, mirroring the reference app's hierarchy.
class ServiceCategory {
  const ServiceCategory({
    required this.code,
    required this.title,
    required this.icon,
    required this.base,
    this.items = const <ServiceMenuItem>[],
    this.opensMarket = false,
  });

  final String code;
  final String title;
  final IconData icon;
  final ServiceType? base;
  final List<ServiceMenuItem> items;

  /// طازة opens the grocery market instead of creating a ride.
  final bool opensMarket;
}

/// Builds the primary tabs from the live service catalogue, so the hierarchy
/// always reflects what is actually priced and bookable (no invented services).
///
/// Tabs, the vehicles each one reveals and their order come from
/// [ServiceArtCatalog] — the same `shared/service_art_catalog.json` the admin
/// dashboard imports — so a tab or vehicle card keeps the key whose artwork the
/// admin saved.
/// The classes one scope offers, as names.
///
/// The rows in `service_vehicle_types`, labelled from `vehicle_types.name_ar`,
/// are the truth: they are what a captain is matched against, so a class the
/// board offers is a class the screen shows and nothing else. [service.variants]
/// stays as the fallback for a device that has no rows yet — the demo fixtures
/// and a first launch offline — where an empty list would take the cards away
/// rather than show an older, honest list.
List<String> _variantsFor(String code, ServiceType? service) {
  final List<String> fromRows = VehicleOptionsSettings.classNamesForScope(code);
  if (fromRows.isNotEmpty) return fromRows;
  return service?.variants ?? const <String>[];
}

List<ServiceCategory> buildServiceCategories(List<ServiceType> services) {
  final Map<String, ServiceType> byCode = <String, ServiceType>{
    for (final ServiceType service in services) service.code: service,
  };

  ServiceMenuItem? menu(String code, {String? variant}) {
    final ServiceType? service = byCode[code];
    if (service == null) return null;
    return ServiceMenuItem(
      label: variant ?? service.name,
      service: service,
      variant: variant,
    );
  }

  final List<ServiceCategory> categories = <ServiceCategory>[];
  for (final ServiceArtTab tab in ServiceArtCatalog.current.tabs) {
    final ServiceType? base = byCode[tab.code];
    if (base == null) continue;

    List<ServiceMenuItem> items = tab.opensMarket
        ? const <ServiceMenuItem>[]
        : _dedupeAndRank(
            <ServiceMenuItem?>[
              for (final String code in tab.services) menu(code),
              for (final String source in tab.variantSources)
                for (final String variant in _variantsFor(source, byCode[source]))
                  if (variant.trim().isNotEmpty && !variant.contains(':'))
                    menu(source, variant: variant),
            ],
            tab.rank,
          );
    if (items.isEmpty && tab.baseWhenNoVariants) {
      final ServiceMenuItem? own = menu(tab.code);
      if (own != null) items = <ServiceMenuItem>[own];
    }

    // The admin can switch a single vehicle off without deleting it from the
    // catalogue, so its artwork and hourly fare are kept for later.
    items = items.where((ServiceMenuItem item) => item.visible).toList();

    categories.add(
      ServiceCategory(
        code: tab.code,
        title: base.name,
        icon: base.iconData,
        base: base,
        items: items,
        opensMarket: tab.opensMarket,
      ),
    );
  }
  return categories;
}

/// Drops null/duplicate labels, then sorts by [rank] (unknown labels keep their
/// catalogue order at the end). The first card to claim a label owns its key, so
/// «ربع نقل» appears once — under «داخل المدينة», not again under بيك اب.
List<ServiceMenuItem> _dedupeAndRank(
  List<ServiceMenuItem?> candidates,
  Map<String, int> rank,
) {
  final Map<String, int> firstSeen = <String, int>{};
  final List<ServiceMenuItem> unique = <ServiceMenuItem>[];
  for (final ServiceMenuItem? item in candidates) {
    if (item == null || firstSeen.containsKey(item.label)) continue;
    firstSeen[item.label] = unique.length;
    unique.add(item);
  }
  unique.sort((ServiceMenuItem a, ServiceMenuItem b) {
    final int rankA = rank[a.label] ?? 50;
    final int rankB = rank[b.label] ?? 50;
    if (rankA != rankB) return rankA.compareTo(rankB);
    return firstSeen[a.label]!.compareTo(firstSeen[b.label]!);
  });
  return unique;
}

/// Which tab owns the service currently drafted on the home screen.
String categoryForService(Iterable<ServiceCategory> categories, ServiceType? service) {
  if (service == null) return categories.isEmpty ? '' : categories.first.code;
  for (final ServiceCategory category in categories) {
    if (category.code == service.code) return category.code;
    if (category.items.any((ServiceMenuItem item) => item.service.code == service.code)) {
      return category.code;
    }
  }
  return categories.isEmpty ? '' : categories.first.code;
}
