import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/safety/screens/safety_settings_screen.dart';

import 'golden_harness.dart';

@Tags(['golden'])
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('safety settings - default (light, RTL)', (tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(const SafetySettingsScreen()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(SafetySettingsScreen),
      matchesGoldenFile('baselines/safety_settings_default.png'),
    );
  });
}
