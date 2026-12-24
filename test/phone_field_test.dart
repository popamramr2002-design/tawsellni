import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/widgets/app_text_field.dart';

/// Every phone input in the app is [AppTextField], so the digit rule lives in
/// that one widget: an Arabic keyboard offers ٠١٢٣٤٥٦٧٨٩, and a field that
/// either drops them or accepts them and then fails its own check cannot be
/// used by the person holding the phone.
void main() {
  testWidgets('a phone field converts Arabic-Indic digits as they are typed',
      (WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: AppTextField(
              fieldKey: const ValueKey<String>('phone'),
              label: 'رقم الهاتف',
              controller: controller,
              keyboardType: TextInputType.phone,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(AppTextField), '٠١٠١٢٣٤٥٦٧٨');
    await tester.pump();

    expect(controller.text, '01012345678');
  });

  testWidgets('a non-phone field keeps what it was given', (WidgetTester tester) async {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppTextField(
            fieldKey: const ValueKey<String>('name'),
            label: 'الاسم',
            controller: controller,
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(AppTextField), 'عمرو ١٢٣');
    await tester.pump();

    expect(controller.text, 'عمرو ١٢٣');
  });
}
