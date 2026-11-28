import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the payment combo field and picks [code] from the sheet.
///
/// The methods used to be fifteen chips on the form itself; they now live in a
/// picker sheet behind one field, so every test that changes the method walks
/// through it.
Future<void> pickPaymentMethod(WidgetTester tester, String code) async {
  await tester.tap(find.byKey(const ValueKey<String>('payment-method-field')));
  await tester.pumpAndSettle();
  final Finder row = find.byKey(ValueKey<String>('payment-method-$code'));
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(row, 120, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
  }
  await tester.tap(row);
  await tester.pumpAndSettle();
}
