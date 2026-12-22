import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../logic/tier_detector.dart';
import 'app_colors.dart';

/// The three tier colour pairs shown by [TierBadge].
///
/// Defaults are the fixed semantics from [AppColors]; the admin can override
/// them through `app_settings.tier_color_intra/inter/travel` (migration 0023).
@immutable
class TierColors {
  const TierColors({
    required this.intraBg,
    required this.intraFg,
    required this.interBg,
    required this.interFg,
    required this.travelBg,
    required this.travelFg,
  });

  final Color intraBg;
  final Color intraFg;
  final Color interBg;
  final Color interFg;
  final Color travelBg;
  final Color travelFg;

  /// The active theme's own green / blue / amber, re-tinted for the brightness
  /// in use. Not a constant any more: a tier chip painted with a light-mode
  /// background would glare on a dark card.
  static TierColors get defaults => TierColors(
        intraBg: AppColors.intraBg,
        intraFg: AppColors.intraFg,
        interBg: AppColors.interBg,
        interFg: AppColors.interFg,
        travelBg: AppColors.travelBg,
        travelFg: AppColors.travelFg,
      );

  Color backgroundFor(RideTier tier) => switch (tier) {
        RideTier.intra => intraBg,
        RideTier.inter => interBg,
        RideTier.travel => travelBg,
      };

  Color foregroundFor(RideTier tier) => switch (tier) {
        RideTier.intra => intraFg,
        RideTier.inter => interFg,
        RideTier.travel => travelFg,
      };

  TierColors copyWith({Color? intraBg, Color? intraFg, Color? interBg, Color? interFg, Color? travelBg, Color? travelFg}) =>
      TierColors(
        intraBg: intraBg ?? this.intraBg,
        intraFg: intraFg ?? this.intraFg,
        interBg: interBg ?? this.interBg,
        interFg: interFg ?? this.interFg,
        travelBg: travelBg ?? this.travelBg,
        travelFg: travelFg ?? this.travelFg,
      );

  @override
  bool operator ==(Object other) =>
      other is TierColors &&
      other.intraBg == intraBg &&
      other.intraFg == intraFg &&
      other.interBg == interBg &&
      other.interFg == interFg &&
      other.travelBg == travelBg &&
      other.travelFg == travelFg;

  @override
  int get hashCode => Object.hash(intraBg, intraFg, interBg, interFg, travelBg, travelFg);
}

/// Process-wide tier palette, mutated like [AppColors] so no screen has to
/// thread a provider argument through.
class TierColorSettings {
  const TierColorSettings._();

  /// An admin override from `app_settings.tier_color_*`; `null` means "use the
  /// active theme's own tier colours".
  static TierColors? _override;

  static TierColors get current => _override ?? TierColors.defaults;

  static void apply(TierColors colors) => _override = colors;

  static void reset() => _override = null;

  /// Reads the three `tier_color_*` columns. Any failure keeps the defaults.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('tier_color_intra, tier_color_inter, tier_color_travel')
          .eq('key', 'theme')
          .maybeSingle();
      if (row == null) return;
      apply(
        TierColors.defaults.copyWith(
          intraBg: _parse(row['tier_color_intra']) ?? TierColors.defaults.intraBg,
          interBg: _parse(row['tier_color_inter']) ?? TierColors.defaults.interBg,
          travelBg: _parse(row['tier_color_travel']) ?? TierColors.defaults.travelBg,
        ),
      );
    } catch (_) {
      // Offline or an older database without the columns: keep the defaults.
    }
  }

  static Color? _parse(Object? raw) {
    if (raw is! String) return null;
    final String cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6 && cleaned.length != 8) return null;
    final int? value = int.tryParse(cleaned, radix: 16);
    if (value == null) return null;
    return Color(cleaned.length == 6 ? 0xFF000000 | value : value);
  }
}
