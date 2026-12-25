import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/l10n/app_ar_strings.dart';

/// One row of the admin-managed `services` catalogue shown on the rider home.
class PlatformService {
  const PlatformService({
    required this.code,
    required this.name,
    this.description = '',
    this.icon = 'grid_view',
    this.imageUrl,
    this.imagePosition = 'background',
    this.colorTheme = '',
    this.sortOrder = 0,
  });

  final String code;
  final String name;
  final String description;
  final String icon;
  final String? imageUrl;
  final String imagePosition;
  final String colorTheme;
  final int sortOrder;

  bool get isSchool => code == 'school';

  /// The Material names the panel offers in `SERVICE_ICONS`
  /// (`admin/lib/constants.ts`). The name is the admin's choice; this map is the
  /// app's half of the binding, so the icon the operator picks is the icon the
  /// rider sees. Keep it in step with that list.
  static const Map<String, IconData> materialIcons = <String, IconData>{
    'local_taxi': Icons.local_taxi_rounded,
    'local_shipping': Icons.local_shipping_rounded,
    'delivery_dining': Icons.delivery_dining_rounded,
    'shopping_basket': Icons.shopping_basket_rounded,
    'school': Icons.school_rounded,
    'grid_view': Icons.grid_view_rounded,
    'location_city': Icons.location_city_rounded,
    'map': Icons.map_rounded,
    'directions_car': Icons.directions_car_rounded,
    'two_wheeler': Icons.two_wheeler_rounded,
    'local_hospital': Icons.local_hospital_rounded,
    'medical_services': Icons.medical_services_rounded,
    'inventory_2': Icons.inventory_2_rounded,
    'home_repair_service': Icons.home_repair_service_rounded,
    'cleaning_services': Icons.cleaning_services_rounded,
    'pets': Icons.pets_rounded,
    'restaurant': Icons.restaurant_rounded,
    'local_pharmacy': Icons.local_pharmacy_rounded,
    'build': Icons.build_rounded,
    'water_drop': Icons.water_drop_rounded,
    'bolt': Icons.bolt_rounded,
    'electric_rickshaw': Icons.electric_rickshaw_rounded,
    'pedal_bike': Icons.pedal_bike_rounded,
    'airport_shuttle': Icons.airport_shuttle_rounded,
    'workspace_premium': Icons.workspace_premium_rounded,
    'directions_car_filled': Icons.directions_car_filled_rounded,
    'agriculture': Icons.agriculture_rounded,
    'fire_truck': Icons.fire_truck_rounded,
  };

  /// The icon the admin saved on `services.icon`: a Material name when the panel
  /// picked one, otherwise the app's own icon for the service code.
  IconData get iconData {
    final IconData? chosen = materialIcons[icon.trim()];
    if (chosen != null) return chosen;
    return fallbackIcon;
  }

  /// The admin's `services.icon` when it is an emoji, else `null`. The panel's
  /// picker offers emojis for the services Material has no icon for.
  String? get emoji {
    final String value = icon.trim();
    if (value.isEmpty || materialIcons.containsKey(value)) return null;
    return value.runes.length <= 2 ? value : null;
  }

  /// The icon the app ships for this code, used when the admin picked nothing
  /// the app can draw.
  IconData get fallbackIcon => switch (code) {
        'ride' => Icons.local_taxi_rounded,
        'ship' => Icons.local_shipping_rounded,
        'delivery_agent' => Icons.delivery_dining_rounded,
        'grocery' => Icons.shopping_basket_rounded,
        'school' => Icons.school_rounded,
        _ => Icons.extension_rounded,
      };
}

/// The home cards come from the `services` table, so the admin hides or shows
/// a service without an app release. Defaults keep the launch state (ride +
/// school) for demo mode and tests.
class PlatformServicesCatalog {
  const PlatformServicesCatalog._();

  static final List<PlatformService> defaults = <PlatformService>[
    PlatformService(code: 'ride', name: kArabicStrings['platformServiceRide'] ?? 'Ride', sortOrder: 1),
    PlatformService(code: 'school', name: kArabicStrings['platformServiceSchool'] ?? 'School', sortOrder: 4),
  ];

  static List<PlatformService> _services = defaults;
  static bool _remoteLoaded = false;

  /// When the list was last read from the database.
  ///
  /// The read keeps the last list on failure, which is right — an offline phone
  /// must still show the services it knows — but a list with no age on it turns
  /// one failed read into yesterday's app: the admin switches a service off and
  /// the tile stays until the next successful read, which may never come. So the
  /// list carries its own age and the home screen asks again when it is old.
  static DateTime? _loadedAt;

  /// When a read was last attempted, successful or not.
  ///
  /// Without it a failed read would look stale on every rebuild, and a screen
  /// that re-reads on every frame never settles. The age is about how long ago
  /// we asked, not only how long ago it worked.
  static DateTime? _lastAttemptAt;

  static const Duration _maxAge = Duration(minutes: 15);

  /// Whether the last attempt to read the catalogue failed.
  ///
  /// The list keeps the last known services on failure, which is right for an
  /// offline phone. What is not right is a phone that has *never* read the
  /// table showing the two launch defaults as if the app only had two services:
  /// [hasLoadedOnce] and this flag are what let the home screen say "could not
  /// load" instead of quietly showing a smaller app.
  static bool _lastAttemptFailed = false;

  static bool get hasLoadedOnce => _remoteLoaded;

  static bool get lastAttemptFailed => _lastAttemptFailed;

  static bool get isStale {
    final DateTime? at = _loadedAt ?? _lastAttemptAt;
    return at == null || DateTime.now().difference(at) > _maxAge;
  }

  /// Re-reads only when the list is older than [_maxAge]. Safe to call from a
  /// build: it returns immediately when the list is fresh, and it records the
  /// attempt so a failing read does not turn into a rebuild loop.
  static Future<void> refreshIfStale() async {
    if (!isStale) return;
    _lastAttemptAt = DateTime.now();
    await applyRemote();
  }

  /// Test seam: the rail reads the admin's `services` table, and a widget test
  /// has no admin. Passing null restores [defaults].
  @visibleForTesting
  static void setActiveForTest(List<PlatformService>? services) {
    _services = services ?? defaults;
  }

  static List<PlatformService> get active => List<PlatformService>.unmodifiable(_services);
  static bool get isRemoteLoaded => _remoteLoaded;

  /// Re-reads the active services; called at startup and on pull-to-refresh.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final List<dynamic> rows = await client
          .from('services')
          .select('code, name_ar, description, icon, image_url, image_position, color_theme, sort_order')
          .eq('active', true)
          .order('sort_order');
      final List<PlatformService> parsed = <PlatformService>[];
      for (final dynamic raw in rows) {
        if (raw is! Map) continue;
        final Map<String, dynamic> data = Map<String, dynamic>.from(raw);
        final String code = (data['code'] ?? '').toString();
        final String name = (data['name_ar'] ?? '').toString();
        if (code.isEmpty || name.isEmpty) continue;
        parsed.add(
          PlatformService(
            code: code,
            name: name,
            description: (data['description'] ?? '').toString(),
            icon: (data['icon'] ?? 'grid_view').toString(),
            imageUrl: (data['image_url'] ?? '').toString().trim().isEmpty
                ? null
                : (data['image_url'] ?? '').toString().trim(),
            imagePosition: (data['image_position'] ?? 'background').toString(),
            colorTheme: (data['color_theme'] ?? '').toString(),
            sortOrder: int.tryParse('${data['sort_order']}') ?? 0,
          ),
        );
      }
      parsed.sort((PlatformService a, PlatformService b) {
        final int byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0 ? byOrder : a.name.compareTo(b.name);
      });
      _services = parsed;
      _remoteLoaded = true;
      _lastAttemptFailed = false;
      _loadedAt = DateTime.now();
    } catch (_) {
      // An offline device or a missing table keeps the last known list.
      _lastAttemptFailed = true;
    }
  }
}

/// Bump after [PlatformServicesCatalog.applyRemote] so Home rebuilds.
final StateProvider<int> platformServicesVersionProvider = StateProvider<int>((ref) => 0);
