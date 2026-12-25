@Tags(['golden'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/profile/presentation/saved_addresses_screen.dart';
import 'package:tawsellni/features/profile/presentation/widgets/address_form_sheet.dart';

import 'golden_harness.dart';

/// The «عنوان جديد» form at 390, blank and after a save attempt.
///
/// Two things the owner saw on his own phone: helper text in red before anything
/// was typed, and «الل» where a placeholder should be. A form a customer fills in
/// once, at a door, has to look calm until he gets something wrong.
void main() {
  setUpAll(loadGoldenFonts);

  setUp(() {
    // One address, so the screen shows the book (and its add button) rather than
    // the empty state.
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

  Future<void> openForm(WidgetTester tester) async {
    await tester.pumpWidget(goldenApp(const SavedAddressesScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester
        .tap(find.byKey(const ValueKey<String>('address-book-add')).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('address-form-save')),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('address form — bottom, blank', (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    await openForm(tester);
    await scrollToEnd(tester);
    await expectLater(
      find.byType(AddressFormSheet),
      matchesGoldenFile('baselines/address_form_bottom_blank_390.png'),
    );
  });

  testWidgets('address form — bottom, after a save with required fields empty',
      (WidgetTester tester) async {
    useGoldenScreen(tester, width: 390, height: 844);
    await openForm(tester);
    await scrollToEnd(tester);
    await tester.tap(find.byKey(const ValueKey<String>('address-form-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await scrollToEnd(tester);
    await expectLater(
      find.byType(AddressFormSheet),
      matchesGoldenFile('baselines/address_form_bottom_saved_390.png'),
    );
  });
}
