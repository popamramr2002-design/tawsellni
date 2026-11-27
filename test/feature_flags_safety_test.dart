import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/config/feature_flags.dart';
import 'package:tawsellni/core/router/routes.dart';

/// Phase A — Step 4: the `safety_panel_enabled` switch is independent from
/// `use_new_shells` and defaults to off.
void main() {
  tearDown(() {
    FeatureFlags.setSafetyPanelEnabled(false);
    FeatureFlags.setUseNewShells(false);
  });

  test('the flag key matches the app_settings row from migration 0031', () {
    expect(FeatureFlags.safetyPanelEnabledKey, 'safety_panel_enabled');
  });

  test('it is off by default', () {
    expect(FeatureFlags.safetyPanelEnabled, isFalse);
  });

  test('it can be switched for a preview', () {
    FeatureFlags.setSafetyPanelEnabled(true);
    expect(FeatureFlags.safetyPanelEnabled, isTrue);

    FeatureFlags.setSafetyPanelEnabled(false);
    expect(FeatureFlags.safetyPanelEnabled, isFalse);
  });

  test('it never changes the landing screen, unlike use_new_shells', () {
    FeatureFlags.setSafetyPanelEnabled(true);
    expect(FeatureFlags.useNewShells, isFalse);
    expect(FeatureFlags.landingLocation(captain: false), AppRoutes.home);
    expect(FeatureFlags.landingLocation(captain: true), AppRoutes.captainHome);
  });

  test('the safety screens stay reachable with the flag off', () {
    FeatureFlags.setSafetyPanelEnabled(false);
    expect(AppRoutes.safetySettings, '/settings/safety');
    expect(AppRoutes.emergencySettings, '/settings/emergency');
  });
}
