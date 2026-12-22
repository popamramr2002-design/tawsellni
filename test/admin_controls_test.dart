import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/theme/theme_settings.dart';
import 'package:tawsellni/core/theme/tier_palette.dart';
import 'package:tawsellni/features/market/data/market_zones.dart';
import 'package:tawsellni/features/rides/domain/pricing_rules.dart';
import 'package:tawsellni/features/rider_orders/data/booking_rules.dart';
import 'package:tawsellni/features/rider_orders/data/service_art_settings.dart';
import 'package:tawsellni/features/rider_orders/data/vehicle_options.dart';

/// Section 2 of the Alpha audit — every value the dashboard claims to control.
///
/// A settings row is only "controlled" when three things line up: the admin page
/// writes the row, the app reads the same key, and the parsed value actually
/// changes behaviour. These tests cover the key names and the parsing half; the
/// dashboard half lives in `admin/tests/settings.test.tsx` and
/// `admin/tests/admin_payments.test.tsx`.
void main() {
  group('pricing_rules', () {
    test('a database without the row prices like the shipped build', () {
      const PricingRules rules = PricingRules.defaults;
      expect(rules.multiplierFor(RideTier.intra), 1.0);
      expect(rules.multiplierFor(RideTier.inter), 1.4);
      expect(rules.multiplierFor(RideTier.travel), 2.8);
      expect(rules.commissionBaseRate, 10);
      expect(rules.taxPct, 0);
    });

    test('the dashboard tier multipliers reach the quote', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'tier_multipliers': <String, dynamic>{'intra': 1.2, 'inter': 1.5, 'travel': 3.1},
      });
      expect(rules.multiplierFor(RideTier.intra), 1.2);
      expect(rules.multiplierFor(RideTier.inter), 1.5);
      expect(rules.multiplierFor(RideTier.travel), 3.1);
    });

    test('commission and tax are read from the row', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'commission_base_rate': 12.5,
        'tax_pct': 14,
      });
      expect(rules.commissionBaseRate, 12.5);
      expect(rules.taxPct, 14);
    });

    test('a malformed row falls back per field instead of throwing', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'tier_multipliers': <String, dynamic>{'intra': 'x'},
        'commission_base_rate': null,
      });
      expect(rules.multiplierFor(RideTier.intra), 1.0);
      expect(rules.commissionBaseRate, 10);
    });

    test('surge_enabled: false switches the peak surcharge off', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'surge_enabled': false,
        'surge_windows': <Map<String, dynamic>>[
          <String, dynamic>{'start': '07:00', 'end': '10:00', 'multiplier': 1.5},
        ],
      });
      expect(rules.surgeRateAt(DateTime(2026, 6, 1, 8)), 0);
    });

    test('a surge window applies its multiplier minus one inside its hours', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'surge_enabled': true,
        'surge_windows': <Map<String, dynamic>>[
          <String, dynamic>{'start': '07:00', 'end': '10:00', 'multiplier': 1.5},
        ],
      });
      expect(rules.surgeRateAt(DateTime(2026, 6, 1, 8)), closeTo(0.5, 1e-9));
      expect(rules.surgeRateAt(DateTime(2026, 6, 1, 12)), 0);
      expect(rules.surgeRateAt(DateTime(2026, 6, 1, 7)), closeTo(0.5, 1e-9));
      // The end bound is exclusive, so 10:00 exactly is not peak.
      expect(rules.surgeRateAt(DateTime(2026, 6, 1, 10)), 0);
    });

    test('a window that crosses midnight covers both sides', () {
      const PricingSurgeWindow window =
          PricingSurgeWindow(start: '23:00', end: '02:00', multiplier: 1.4);
      expect(window.covers(DateTime(2026, 6, 1, 23, 30)), isTrue);
      expect(window.covers(DateTime(2026, 6, 1, 1, 30)), isTrue);
      expect(window.covers(DateTime(2026, 6, 1, 12)), isFalse);
    });

    test('cancellation and waiting fees survive the round trip', () {
      final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
        'cancellation_fee': 7,
        'waiting_fee': 2.5,
      });
      expect(rules.cancellationFee, 7);
      expect(rules.waitingFee, 2.5);
    });
  });

  group('app_settings row keys the app reads', () {
    test('each settings class points at the key the dashboard writes', () {
      expect(VehicleOptionsSettings.rowKey, 'vehicle_options');
      expect(BookingRules.rowKey, 'booking_rules');
      expect(MarketZones.rowKey, 'market_zones');
      expect(ServiceArtSettings.rowKey, 'service_art');
      expect(ThemeSettings.rowKey, 'theme');
    });

    test('the same keys exist in the dashboard source', () {
      final String dashboard = <String>[
        File('admin/app/service-art/page.tsx').readAsStringSync(),
        File('admin/app/services/detail/page.tsx').readAsStringSync(),
        File('admin/app/market-zones/page.tsx').readAsStringSync(),
        File('admin/app/settings/page.tsx').readAsStringSync(),
        File('admin/components/settings-advanced.tsx').readAsStringSync(),
        File('admin/app/pricing/page.tsx').readAsStringSync(),
      ].join('\n');
      for (final String key in <String>[
        'vehicle_options',
        'booking_rules',
        'market_zones',
        'service_art',
        'theme',
        'pricing_rules',
        'payments',
      ]) {
        expect(dashboard.contains("'$key'"), isTrue, reason: key);
      }
    });
  });

  group('theme', () {
    test('font scale is clamped to the dashboard slider bounds', () {
      expect(ThemeSettings.minFontScale, 0.85);
      expect(ThemeSettings.maxFontScale, 1.35);
      expect(ThemeSettings.minFontScale, lessThan(ThemeSettings.maxFontScale));
    });

    test('the three tiers keep three distinct default colours', () {
      final TierColors colors = TierColors.defaults;
      expect(
        <Color>{colors.intraBg, colors.interBg, colors.travelBg},
        hasLength(3),
      );
    });
  });

  group('feature flags', () {
    /// The keys `FeatureFlags.applyRemote()` actually pulls from `app_settings`.
    List<String> remoteKeysInSource() {
      final String source = File('lib/core/config/feature_flags.dart').readAsStringSync();
      final int call = source.indexOf("inFilter('key'");
      expect(call, greaterThan(0), reason: 'applyRemote no longer filters by key');
      final int open = source.indexOf('[', call);
      final int close = source.indexOf(']', open);
      // The list holds constant names (`useNewShellsKey`), so resolve each one
      // through its `static const String … = '…'` declaration.
      final Map<String, String> declared = <String, String>{
        for (final RegExpMatch match
            in RegExp(r"static const String (\w+) = '([a-z_]+)'").allMatches(source))
          match.group(1)!: match.group(2)!,
      };
      return source
          .substring(open + 1, close)
          .split(',')
          .map((String part) => part.trim())
          .where((String part) => part.isNotEmpty)
          .map((String name) => declared[name] ?? 'unresolved:$name')
          .toList();
    }

    /// Every flag the dashboard renders a toggle for.
    List<String> adminFlagKeys() {
      final String source = File('admin/lib/constants.ts').readAsStringSync();
      final int start = source.indexOf('export const FEATURE_FLAGS');
      final int end = source.indexOf('export type PaymentMethod');
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      return RegExp(r"key: '([a-z_]+)'")
          .allMatches(source.substring(start, end))
          .map((RegExpMatch match) => match.group(1)!)
          .toList();
    }

    test('only four flags are read from the database', () {
      // Deliberate: a stale `false` row must never turn a released screen back
      // into «قيد التطوير». Everything else is a local, on-by-default switch.
      //
      // `card_payments_enabled` is the one exception, and it is remote on
      // purpose: card payments stay off until the company exists, so the owner
      // has to be able to switch them without a release, and a stale `false`
      // row is exactly the state we want there.
      expect(
        remoteKeysInSource(),
        <String>[
          'use_new_shells',
          'safety_panel_enabled',
          'realtime_enabled',
          'card_payments_enabled',
        ],
      );
    });

    test('the three remote keys are the three documented constants', () {
      expect(FeatureFlags.useNewShellsKey, 'use_new_shells');
      expect(FeatureFlags.safetyPanelEnabledKey, 'safety_panel_enabled');
      expect(FeatureFlags.realtimeEnabledKey, 'realtime_enabled');
    });

    test('every dashboard toggle names a flag the app defines', () {
      final String source = File('lib/core/config/feature_flags.dart').readAsStringSync();
      final List<String> adminKeys = adminFlagKeys();
      expect(adminKeys, hasLength(22));
      for (final String key in adminKeys) {
        expect(source.contains("'$key'"), isTrue, reason: 'the app never defines $key');
      }
    });

    test('nineteen of the twenty-two dashboard switches are local by design', () {
      final Set<String> remote = remoteKeysInSource().toSet();
      final int local = adminFlagKeys().where((String key) => !remote.contains(key)).length;
      expect(local, 19);
    });

    test('use_new_shells decides which landing screen a user gets', () {
      expect(
        FeatureFlags.landingLocation(captain: false, newShells: false),
        '/home',
      );
      expect(
        FeatureFlags.landingLocation(captain: true, newShells: false),
        isNot('/home'),
      );
      expect(
        FeatureFlags.landingLocation(captain: false, newShells: true),
        isNot(FeatureFlags.landingLocation(captain: false, newShells: false)),
      );
    });

    test('with the shell flag off no legacy path is redirected', () {
      expect(FeatureFlags.shellRedirectFor('/home', captain: false, newShells: false), isNull);
    });
  });
}
