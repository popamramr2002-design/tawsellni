import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';

/// Two audiences, two rules.
///
/// The owner's decision: the cook is a woman, so everything addressed to her
/// stays feminine. The customer is a man or a woman, so nothing addressed to the
/// customer may be gendered — and a masculine imperative is not neutral, it is
/// the other half of the same mistake. That is why this test fails on both.
///
/// The fix for a gendered imperative is a noun, not the other gender: «إتمام
/// الطلب», not «أكملي الطلب» and not «أكمل الطلب».
void main() {
  /// The screens a customer sees. The cook's screens and the apply form are
  /// deliberately not here: they are addressed to her, in the feminine, on
  /// purpose.
  const List<String> customerScreens = <String>[
    'lib/features/kitchens/presentation/kitchens_home_screen.dart',
    'lib/features/kitchens/presentation/kitchen_screen.dart',
    'lib/features/kitchens/presentation/kitchen_cart_screen.dart',
    'lib/features/kitchens/presentation/kitchen_checkout_screen.dart',
    'lib/features/kitchens/presentation/kitchen_order_screen.dart',
    'lib/features/kitchens/presentation/widgets/kitchen_widgets.dart',
  ];

  const List<String> cookScreens = <String>[
    'lib/features/kitchens/presentation/cook_apply_screen.dart',
    'lib/features/kitchens/presentation/cook_orders_screen.dart',
    'lib/features/kitchens/presentation/cook_menu_screen.dart',
  ];

  /// Second-person feminine forms: imperative, present and possessive-verb.
  final RegExp feminine = RegExp(
    r'(اطلبي|أضيفي|ضيفي|اختاري|أكملي|كمّلي|ابدئي|شوفي|جرّبي|افتحي|سجّلي|'
    r'اكتبي|حدّدي|راجعي|تواصلي|فضّي|أكّدي|اتفرجي|ابعتي|صوري|تقدري|عايزة|محتاجة|بتطبخي|بتعملي)',
  );

  /// Second-person masculine imperatives, which are equally not neutral.
  final RegExp masculine = RegExp(
    r'(^|[\s.،])(أضف|ضيف|اختار|اتفرج|كمّل|ابدأ|أكّد|جرّب|افتح|سجّل|اكتب|'
    r'حدّد|راجع|تواصل|فضّي|اطلب|أكمل|شوف)(?=[\s.،…]|$)',
  );

  /// A CTA that invites a cook to open her kitchen, shown on the customer
  /// storefront. It is addressed to her, so it stays feminine; it is listed here
  /// so the exception is a decision someone made, not an oversight.
  const Set<String> feminineAllowed = <String>{'kitchenOpenKitchen'};

  Set<String> keysOf(List<String> files) {
    final RegExp call = RegExp(r"l10n\.t\('([a-zA-Z0-9_]+)'");
    final Set<String> keys = <String>{};
    for (final String path in files) {
      // A screen that is not in this checkout is skipped, so the same test works
      // on main (customer screens only) and on the cook branch (both).
      final File file = File(path);
      if (!file.existsSync()) continue;
      for (final RegExpMatch match in call.allMatches(file.readAsStringSync())) {
        keys.add(match.group(1)!);
      }
    }
    return keys;
  }

  test('no customer-facing string addresses the reader as a woman or a man', () {
    final List<String> offenders = <String>[];
    for (final String key in keysOf(customerScreens)) {
      if (feminineAllowed.contains(key)) continue;
      final String text = kArabicStrings[key] ?? '';
      if (text.isEmpty) continue;
      final RegExpMatch? fem = feminine.firstMatch(text);
      final RegExpMatch? masc = masculine.firstMatch(text);
      if (fem != null) offenders.add('$key: «$text» — feminine «${fem.group(0)}»');
      if (masc != null) offenders.add('$key: «$text» — masculine «${masc.group(2)}»');
    }
    expect(
      offenders,
      isEmpty,
      reason: 'A customer can be a man or a woman. Rephrase as a noun or a '
          'statement, do not switch the gender:\n${offenders.join('\n')}',
    );
  });

  test('the strings addressed to the cook stay feminine', () {
    int feminineStrings = 0;
    for (final String key in keysOf(cookScreens)) {
      final String text = kArabicStrings[key] ?? '';
      if (text.isEmpty) continue;
      if (feminine.hasMatch(text)) feminineStrings++;
    }
    // If someone neutralises her screens this drops, which is the regression the
    // owner named in the same breath as the customer rule.
    expect(
      feminineStrings,
      greaterThanOrEqualTo(6),
      reason: 'The cook is a woman; her screens address her in the feminine.',
    );
  });

  test('the customer call to action is a noun, not an imperative', () {
    // Stated separately because it is the pattern the owner asked for: the way
    // out of a gendered imperative is a noun.
    expect(kArabicStrings['kitchenCheckout'], 'إتمام الطلب');
    expect(kArabicStrings['kitchenPlaceOrder'], 'إرسال الطلب');
    expect(kArabicStrings['kitchenAddToCart'], 'إضافة للسلة');
  });
}
