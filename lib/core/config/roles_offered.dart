import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../features/auth/domain/entities/app_user.dart';
import '../config/app_config.dart';

/// Which roles the platform offers, as the operator set them in the panel.
///
/// His words: «عايز اى قيمة متغيرة يتحكم بها الادمن». The role picker used to
/// draw six tiles from six literals, so turning a role off was a code change and
/// a release. It reads `app_settings.roles_offered` now — a jsonb list under one
/// key — and falls back to every role this build knows when the read fails, so
/// an offline device still shows a picker.
///
/// **Turning a role off stops offering it; it does not take it from anyone who
/// already holds it.** Availability is about the picker, not about the gate: a
/// captain stays a captain. The panel page says so, because that is the part an
/// operator would get wrong.
class RolesOffered {
  const RolesOffered._();

  static const String settingKey = 'roles_offered';

  /// Every role this build can render, in the order the picker shows them.
  /// `admin` is deliberately absent: it is not something a person picks.
  static const List<UserRole> all = <UserRole>[
    // Grouped by the papers a role owes, not alphabetically: the three that
    // drive come first, then the kitchen, then the trades, then the parent. Each
    // stays its own tile — a rider and a captain are different accounts even
    // when they owe the same papers.
    UserRole.rider,
    UserRole.captain,
    UserRole.deliveryAgent,
    UserRole.cook,
    UserRole.merchant,
    UserRole.artisan,
    UserRole.guardian,
  ];

  /// The merchant is the one role shipped dark: its own shop surface does not
  /// exist yet, so a person who picked it would land on their documents and go
  /// no further. It is in [all] so the panel can switch it on the day that
  /// surface lands, and off again if it is not ready.
  static Set<UserRole> _enabled = <UserRole>{
    for (final UserRole role in all)
      if (role != UserRole.merchant) role,
  };

  /// The roles to offer right now, in [all]'s order.
  static List<UserRole> get enabled =>
      <UserRole>[for (final UserRole role in all) if (_enabled.contains(role)) role];

  static bool isEnabled(UserRole role) => _enabled.contains(role);

  /// Reads the operator's list. Any failure keeps what this build shipped with.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final sb.SupabaseClient client = sb.Supabase.instance.client;
      final dynamic row = await client
          .from('app_settings')
          .select('value')
          .eq('key', settingKey)
          .maybeSingle();
      final Set<UserRole>? parsed = parse(row is Map ? row['value'] : null);
      if (parsed != null) _enabled = parsed;
    } catch (_) {
      // A missing table, a missing key or an offline device: keep the defaults.
    }
  }

  /// Reads the stored value: `{"roles": ["rider", "captain"]}`, or a bare list.
  /// Returns null when the value says nothing usable, so the caller keeps the
  /// defaults rather than offering nobody anything.
  static Set<UserRole>? parse(Object? value) {
    Object? raw = value;
    if (raw is Map) raw = raw['roles'];
    if (raw is! List) return null;
    final Set<UserRole> roles = <UserRole>{};
    for (final Object? item in raw) {
      final String name = '${item ?? ''}'.trim();
      if (name.isEmpty) continue;
      final UserRole? match = all
          .where((UserRole role) => role.apiValue == name || role.name == name)
          .firstOrNull;
      if (match != null) roles.add(match);
    }
    return roles.isEmpty ? null : roles;
  }

  /// Test seam: the boot step writes here.
  static void setForTest(Set<UserRole> roles) => _enabled = roles;

  static void resetForTest() => _enabled = <UserRole>{
        for (final UserRole role in all)
          if (role != UserRole.merchant) role,
      };
}
