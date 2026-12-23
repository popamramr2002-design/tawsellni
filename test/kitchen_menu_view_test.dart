import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The customer menu reads the view, the cook's menu reads the table.
///
/// `kitchen_dishes` has one public policy, and its predicate asks whether the
/// kitchen is active by selecting from `kitchens` — which anon cannot read. The
/// subquery comes back empty, the policy filters every row, and a signed-out
/// visitor sees an empty menu. That was true from the first deploy and looked
/// exactly like "no dishes yet".
///
/// `kitchen_menu` answers the same question the way `kitchen_cards` does for the
/// kitchen list. This test holds the two paths apart, because the failure is
/// invisible in a signed-in test and a screenshot of a demo repository.
void main() {
  final String repository =
      File('lib/features/kitchens/data/supabase_kitchen_repository.dart').readAsStringSync();

  /// The body of one method: from its name to the next method at the same
  /// indentation. Deliberately loose about the return type, which can itself
  /// contain angle brackets.
  String method(String name) {
    final RegExpMatch? match = RegExp('\\b$name\\(').firstMatch(repository);
    expect(match, isNotNull, reason: '$name is not in the repository');
    final int bodyStart = repository.indexOf('{', match!.end);
    final int bodyEnd = repository.indexOf('\n  }', bodyStart);
    expect(bodyStart, greaterThan(0));
    expect(bodyEnd, greaterThan(bodyStart));
    return repository.substring(bodyStart, bodyEnd);
  }

  test('the customer menu reads kitchen_menu', () {
    final String body = method('dishes');
    expect(body, contains("from('kitchen_menu')"));
    expect(body, isNot(contains("from('kitchen_dishes')")));
  });

  test('the cook menu keeps reading the table, scoped by membership', () {
    final String body = method('cookMenu');
    expect(body, contains("from('kitchen_dishes')"));
  });

  test('her writes still go to the table, never to the view', () {
    for (final String write in <String>['saveDish', 'deleteDish', 'setDishAvailable']) {
      final String body = method(write);
      expect(body, isNot(contains('kitchen_menu')), reason: '$write must write the table');
    }
  });
}
