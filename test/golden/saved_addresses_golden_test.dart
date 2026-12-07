import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/profile/presentation/saved_addresses_screen.dart';

import 'golden_harness.dart';

@Tags(['golden'])
void main() {
  setUpAll(loadGoldenFonts);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('saved addresses - default (light, RTL)', (tester) async {
    useGoldenScreen(tester);
    await tester.pumpWidget(
      goldenApp(const SavedAddressesScreen()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(SavedAddressesScreen),
      matchesGoldenFile('baselines/saved_addresses_default.png'),
    );
  });
}
