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
    this.colorTheme = '#FF6B35',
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

  IconData get iconData => switch (code) {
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
            colorTheme: (data['color_theme'] ?? '#FF6B35').toString(),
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
    } catch (_) {
      // An offline device or a missing table keeps the last known list.
    }
  }
}

/// Bump after [PlatformServicesCatalog.applyRemote] so Home rebuilds.
final StateProvider<int> platformServicesVersionProvider = StateProvider<int>((ref) => 0);
