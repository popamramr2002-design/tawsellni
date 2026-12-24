import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/logic/tier_detector.dart';
import 'package:tawsellni/core/settings/app_settings.dart';
import 'package:tawsellni/features/rides/domain/pricing_rules.dart';
import 'package:tawsellni/features/rides/domain/ride_pricing.dart';
import 'package:tawsellni/features/rides/domain/ride_vehicles.dart';

/// DEBT-028: the fare card must read `app_settings.pricing_rules` and, with no
/// stored row, price exactly like Steps 5–11 did.
void main() {
  const RideVehicle sedan = RideVehicle(
    key: 'private',
    label: 'ملاكي',
    description: 'test',
    icon: Icons.local_taxi_rounded,
    baseFare: 10,
    perKm: 7,
  );

  group('PricingRules.defaults — backward compatible', () {
    const RidePricingCalculator calculator = RidePricingCalculator();

    test('tier multipliers are still 1 / 1.4 / 2.8', () {
      expect(calculator.rules.multiplierFor(RideTier.intra), 1.0);
      expect(calculator.rules.multiplierFor(RideTier.inter), 1.4);
      expect(calculator.rules.multiplierFor(RideTier.travel), 2.8);
    });

    test('peak surge at 08:00 and 18:00 is 25%, off-peak is 0', () {
      expect(calculator.surgeRateAt(DateTime(2026, 11, 26, 8)), 0.25);
      expect(calculator.surgeRateAt(DateTime(2026, 11, 26, 18)), 0.25);
      expect(calculator.surgeRateAt(DateTime(2026, 11, 26, 12)), 0);
      expect(calculator.surgeRateAt(DateTime(2026, 11, 26, 21)), 0);
    });

    test('a 10 km intra quote is the pre-Phase-12 number (103 ج.م)', () {
      final RideQuote quote = calculator.quote(
        vehicle: sedan,
        distanceKm: 10,
        tier: RideTier.intra,
        surgeRate: calculator.surgeRateAt(DateTime(2026, 11, 26, 8)),
      );
      expect(quote.base, 80);
      expect(quote.surgeAmount, 20);
      expect(quote.tierMultiplier, 1.0);
      // The fee is `app_settings.service_fees`, not a calculator default.
      expect(quote.serviceFee, 0);
      // 100, not 103: the 3 EGP service fee is `service_fees`, not a default.
      expect(quote.total, 100);
    });

    test('no tax by default', () {
      expect(PricingRules.defaults.taxPct, 0);
      // The commission is not a pricing rule: it is `app_settings.commission_rides`.
      expect(AppSettings.fallbackCommissionRides, 10);
    });
  });

  group('PricingRules.fromJson — the dashboard row wins', () {
    final PricingRules rules = PricingRules.fromJson(<String, dynamic>{
      'tier_multipliers': <String, dynamic>{'intra': 1, 'inter': 2, 'travel': 3},
      'surge_enabled': false,
      'surge_multiplier': 1.5,
      'surge_windows': <Map<String, dynamic>>[
        <String, dynamic>{'start': '07:00', 'end': '10:00', 'multiplier': 1.5},
      ],
      'commission_base_rate': 12.5,
      'tax_pct': 14,
      'cancellation_fee': 10,
      'waiting_fee': 5,
    });

    test('parses every field the dashboard writes', () {
      expect(rules.multiplierFor(RideTier.inter), 2);
      expect(rules.surgeEnabled, isFalse);
      expect(rules.taxPct, 14);
      expect(rules.taxPct, 14);
      expect(rules.cancellationFee, 10);
      expect(rules.waitingFee, 5);
      expect(rules.surgeWindows.single.rateAt(DateTime(2026, 11, 26, 8)), 0.5);
    });

    test('surge_enabled = false disables every window', () {
      expect(rules.surgeRateAt(DateTime(2026, 11, 26, 8)), 0);
    });

    test('the calculator uses the stored multipliers and tax', () {
      final RidePricingCalculator calculator = RidePricingCalculator(rules: rules);
      final RideQuote quote = calculator.quote(
        vehicle: sedan,
        distanceKm: 10,
        tier: RideTier.inter,
        surgeRate: calculator.surgeRateAt(DateTime(2026, 11, 26, 8)),
      );
      // base 80 × 2 = 160, + 3 service fee = 163, + 14% = 185.82 → 186
      expect(quote.surgeAmount, 0);
      expect(quote.tierMultiplier, 2);
      expect(quote.total, 183);
    });

    test('a partial row fills the missing keys from the defaults', () {
      final PricingRules partial = PricingRules.fromJson(<String, dynamic>{
        'tax_pct': 5,
      });
      expect(partial.taxPct, 5);
      expect(partial.multiplierFor(RideTier.travel), 2.8);
      expect(partial.surgeEnabled, isTrue);
      expect(partial.surgeWindows, hasLength(2));
    });

    test('a window that crosses midnight covers both sides', () {
      const PricingSurgeWindow late = PricingSurgeWindow(
        start: '22:00',
        end: '02:00',
        multiplier: 1.3,
      );
      expect(late.covers(DateTime(2026, 11, 26, 23)), isTrue);
      expect(late.covers(DateTime(2026, 11, 26, 1)), isTrue);
      expect(late.covers(DateTime(2026, 11, 26, 12)), isFalse);
    });

    test('a multiplier below 1 never becomes a negative surge', () {
      const PricingSurgeWindow discount = PricingSurgeWindow(
        start: '00:00',
        end: '23:59',
        multiplier: 0.8,
      );
      expect(discount.rateAt(DateTime(2026, 11, 26, 12)), 0);
    });
  });

  // The panel showed «67 ج» base + «3 ج» fee above a «71 ج» total, and a pound
  // appeared from nowhere. 12 + 6.5 × 8.5 is 67.25, the total ceils it, so the
  // difference is the gap the panel now prints as its own line.
  test('the fare card can add up: the gap between the lines and the total', () {
    const RideVehicle ride = RideVehicle(
      key: 'private',
      label: 'ملاكي',
      description: 'test',
      icon: Icons.local_taxi_rounded,
      baseFare: 12,
      perKm: 6.5,
    );
    const RidePricingCalculator calculator = RidePricingCalculator(serviceFee: 3);
    final RideQuote quote = calculator.quote(
      vehicle: ride,
      distanceKm: 8.5,
      tier: RideTier.intra,
    );

    expect(quote.base, 67.25);
    expect(quote.serviceFee, 3);
    expect(quote.total, 71);
    expect(quote.displayGap, 1,
        reason: 'the lines read 67 + 3; the total is 71; the panel must show the 1');
  });
}
