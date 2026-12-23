// Suite tag must sit above the imports, or the test runner ignores it.
@Tags(['golden'])
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/profile/presentation/saved_addresses_screen.dart';

import 'golden_harness.dart';

void main() {
  setUpAll(loadGoldenFonts);

  setUp(() async {
    // One saved address, in the shape the form writes, so the golden shows the
    // list a rider actually sees: the label first and the written address under
    // it. A guest reads the same book from the `anon` key.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'address_book_v2_anon': jsonEncode(<Map<String, Object>>[
        <String, Object>{
          'id': 'a-home',
          'label': 'البيت',
          'area': 'المعادي',
          'street': 'شارع 9',
          'building': '12',
          'floor': '3',
          'apartment': '5',
          'landmark': 'جنب صيدلية النور',
          'formatted_address': '',
          'phone': '01012345678',
          'is_default': true,
        },
      ]),
    });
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
