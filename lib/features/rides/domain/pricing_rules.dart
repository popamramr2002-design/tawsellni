import '../../../core/logic/tier_detector.dart';
import '../../../core/utils/json_utils.dart';

/// One peak window of `app_settings.pricing_rules.surge_windows`.
///
/// The dashboard stores `start`/`end` as `'HH:MM'` and a **multiplier** (1.25),
/// while the quote card wants a **rate** (0.25). [rateAt] converts, so the two
/// sides cannot drift apart.
class PricingSurgeWindow {
  const PricingSurgeWindow({
    required this.start,
    required this.end,
    required this.multiplier,
  });

  final String start;
  final String end;
  final double multiplier;

  factory PricingSurgeWindow.fromMap(Map<String, dynamic> map) => PricingSurgeWindow(
        start: Json.str(map['start'], '00:00'),
        end: Json.str(map['end'], '00:00'),
        multiplier: Json.dbl(map['multiplier'], 1),
      );

  int get _startMinutes => _minutes(start);

  int get _endMinutes => _minutes(end);

  /// `true` when [at]'s time of day falls in `[start, end)`. An end before the
  /// start is read as a window that crosses midnight.
  bool covers(DateTime at) {
    final int now = at.hour * 60 + at.minute;
    final int from = _startMinutes;
    final int to = _endMinutes;
    if (from == to) return false;
    if (from < to) return now >= from && now < to;
    return now >= from || now < to;
  }

  double rateAt(DateTime at) {
    if (!covers(at)) return 0;
    final double rate = multiplier - 1;
    return rate <= 0 ? 0 : rate;
  }

  static int _minutes(String value) {
    final List<String> parts = value.split(':');
    final int hours = int.tryParse(parts.first.trim()) ?? 0;
    final int minutes = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 0 : 0;
    return hours.clamp(0, 23).toInt() * 60 + minutes.clamp(0, 59).toInt();
  }
}

/// The admin's fare settings (`app_settings.pricing_rules`), as written by
/// `admin/app/pricing/page.tsx`.
///
/// [defaults] is deliberately **not** the dashboard's `DEFAULT_RULES`: it mirrors
/// what the app shipped before Phase 12 (tier multipliers 1 / 1.4 / 2.8, 25%
/// surge at 07–10 and 16–20, 10% commission, no tax), so a build without the
/// row prices exactly like Steps 5–11. Once the where the row exists, its values
/// win — including `surge_enabled: false`, which turns the peak surcharge off.
class PricingRules {
  const PricingRules({
    this.tierMultipliers = const <RideTier, double>{
      RideTier.intra: 1,
      RideTier.inter: 1.4,
      RideTier.travel: 2.8,
    },
    this.surgeEnabled = true,
    this.surgeMultiplier = 1.25,
    this.surgeWindows = const <PricingSurgeWindow>[
      PricingSurgeWindow(start: '07:00', end: '10:00', multiplier: 1.25),
      PricingSurgeWindow(start: '16:00', end: '20:00', multiplier: 1.25),
    ],
    this.commissionBaseRate = 10,
    this.taxPct = 0,
    this.cancellationFee = 0,
    this.waitingFee = 0,
  });

  static const PricingRules defaults = PricingRules();

  final Map<RideTier, double> tierMultipliers;
  final bool surgeEnabled;

  /// Used only when [surgeWindows] is empty: rate = multiplier − 1.
  final double surgeMultiplier;
  final List<PricingSurgeWindow> surgeWindows;
  final double commissionBaseRate;
  final double taxPct;

  /// Stored for the cancellation/waiting-fee screens; no checkout applies them
  /// yet (they are parsed so an admin edit is never silently dropped).
  final double cancellationFee;
  final double waitingFee;

  factory PricingRules.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> tiers = Json.map(json['tier_multipliers']);
    final List<Map<String, dynamic>> windows = Json.maps(json['surge_windows']);
    return PricingRules(
      tierMultipliers: <RideTier, double>{
        RideTier.intra: Json.dbl(tiers['intra'], defaults.tierMultipliers[RideTier.intra]!),
        RideTier.inter: Json.dbl(tiers['inter'], defaults.tierMultipliers[RideTier.inter]!),
        RideTier.travel: Json.dbl(tiers['travel'], defaults.tierMultipliers[RideTier.travel]!),
      },
      surgeEnabled: Json.boolean(json['surge_enabled'], defaults.surgeEnabled),
      surgeMultiplier: Json.dbl(json['surge_multiplier'], defaults.surgeMultiplier),
      surgeWindows: windows.isEmpty
          ? defaults.surgeWindows
          : windows.map(PricingSurgeWindow.fromMap).toList(growable: false),
      commissionBaseRate: Json.dbl(json['commission_base_rate'], defaults.commissionBaseRate),
      taxPct: Json.dbl(json['tax_pct'], defaults.taxPct),
      cancellationFee: Json.dbl(json['cancellation_fee'], defaults.cancellationFee),
      waitingFee: Json.dbl(json['waiting_fee'], defaults.waitingFee),
    );
  }

  double multiplierFor(RideTier tier) => tierMultipliers[tier] ?? 1;

  /// Surge rate that applies at [at] (0 when surge is off or no window matches).
  double surgeRateAt(DateTime at) {
    if (!surgeEnabled) return 0;
    for (final PricingSurgeWindow window in surgeWindows) {
      final double rate = window.rateAt(at);
      if (rate > 0) return rate;
    }
    if (surgeWindows.isEmpty) {
      final double rate = surgeMultiplier - 1;
      return rate > 0 ? rate : 0;
    }
    return 0;
  }
}
