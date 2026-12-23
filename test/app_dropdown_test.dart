import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/widgets/app_dropdown.dart';

/// The two states the captain onboarding screen needed and the widget did not
/// have: an item that is shown and refused, and a list that changes under the
/// open sheet.
void main() {
  Widget host(Widget child) => MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      );

  /// The menu item itself, never the field's own text: the field shows the
  /// chosen value and carries the same string, so an unscoped finder taps the
  /// field and the test passes without opening anything.
  Finder menuItem(String label) => find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text(label),
      );

  testWidgets('a disabled item is shown, and the same item is chosen when enabled',
      (WidgetTester tester) async {
    String? chosen;
    Widget build({bool refuseBus = true}) => host(
          AppDropdown<String>(
            fieldKey: const ValueKey<String>('type'),
            label: 'نوع المركبة',
            value: 'scooter',
            items: const <String>['scooter', 'bus'],
            labelOf: (String v) => v == 'bus' ? 'أتوبيس (قريباً)' : 'سكوتر',
            disabledOf: refuseBus ? (String v) => v == 'bus' : null,
            onChanged: (String? v) => chosen = v,
          ),
        );

    // Refused: shown, labelled, and a tap that changes nothing.
    await tester.pumpWidget(build());
    await tester.tap(find.byKey(const ValueKey<String>('type')));
    await tester.pumpAndSettle();
    expect(menuItem('أتوبيس (قريباً)'), findsOneWidget);
    await tester.tap(menuItem('أتوبيس (قريباً)'));
    await tester.pumpAndSettle();
    expect(chosen, isNull, reason: 'a disabled item must not be chosen');
    // A disabled item does not even dismiss the menu, so the barrier does.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // The control: the identical finder, the identical tap, enabled.
    chosen = null;
    await tester.pumpWidget(build(refuseBus: false));
    await tester.tap(find.byKey(const ValueKey<String>('type')));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('أتوبيس (قريباً)'));
    await tester.pumpAndSettle();
    expect(chosen, 'bus', reason: 'the finder must really tap the item');
  });
}
