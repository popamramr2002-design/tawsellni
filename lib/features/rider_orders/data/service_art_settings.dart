import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';

/// One admin-chosen look for a primary tab or a vehicle card.
///
/// `imageUrl` wins over `iconName`; when both are empty the app keeps its own
/// vector illustration. Nothing here is required, so an empty row means the
/// built-in drawings are used.
class ServiceArtOverride {
  const ServiceArtOverride({this.imageUrl = '', this.iconName = ''});

  final String imageUrl;
  final String iconName;

  bool get isEmpty => imageUrl.isEmpty && iconName.isEmpty;

  factory ServiceArtOverride.fromMap(Map<String, dynamic> map) {
    return ServiceArtOverride(
      imageUrl: (map['image'] ?? map['image_url'] ?? '').toString().trim(),
      iconName: (map['icon'] ?? '').toString().trim(),
    );
  }
}

/// Reads the admin-managed artwork row (`app_settings` where key = 'service_art').
///
/// The table is readable by everyone and writable only by admins (see
/// `supabase/migrations/0013_service_art.sql`). Loaded once at startup next to
/// the brand palette, so every tab/vehicle card can look up its override
/// synchronously while building. Any failure keeps the built-in drawings.
class ServiceArtSettings {
  const ServiceArtSettings._();

  static const String rowKey = 'service_art';

  static Map<String, ServiceArtOverride> _overrides =
      const <String, ServiceArtOverride>{};

  /// Bumped every time the admin row is re-read. The admin can re-upload a file
  /// under the same URL, so the URL alone cannot be trusted as a cache key.
  static int _revision = 0;

  /// Override stored for a tab code (`inside_city`) or an item key
  /// (`intercity:ملاكي`, `scooter`).
  static ServiceArtOverride? forKey(String key) => _overrides[key];

  /// URL with the current revision appended, so pulling to refresh fetches the
  /// new bytes behind an unchanged artwork URL instead of a stale cached copy.
  static String versionedUrl(String url) {
    if (url.isEmpty || _revision == 0) return url;
    return '$url${url.contains('?') ? '&' : '?'}v=$_revision';
  }

  /// Re-reads the admin row; called at startup and on pull-to-refresh.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      final Object? value = row?['value'];
      if (value is! Map) return;

      final Map<String, ServiceArtOverride> parsed =
          <String, ServiceArtOverride>{};
      value.forEach((Object? key, Object? raw) {
        if (key == null || raw is! Map) return;
        final ServiceArtOverride override =
            ServiceArtOverride.fromMap(Map<String, dynamic>.from(raw));
        if (!override.isEmpty) parsed[key.toString()] = override;
      });
      _overrides = parsed;
      // New revision for every successful read: the next build requests the
      // artwork again, even when the stored URLs are identical.
      _revision++;
    } catch (_) {
      // A missing table or offline device must never block startup.
    }
  }
}
