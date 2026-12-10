import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/widgets/app_widgets.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/screens/emergency_contacts_screen.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 4: `/settings/emergency`, add / edit / delete + validation.
void main() {
  late FakeSafetyRepository repository;

  // The editor is a bottom sheet: the fields are AppTextFields keyed through
  // their `fieldKey`, and the actions expose the keys built by
  // PrimaryButton / SecondaryButton.
  const ValueKey<String> nameKey =
      ValueKey<String>('emergency-contact-name-field');
  const ValueKey<String> phoneKey =
      ValueKey<String>('emergency-contact-phone-field');
  const ValueKey<String> relationKey =
      ValueKey<String>('emergency-contact-relation-field');
  const ValueKey<String> saveKey = ValueKey<String>('primary-button-حفظ');
  const ValueKey<String> cancelKey = ValueKey<String>('secondary-button-إلغاء');

  setUp(() {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
  });

  tearDown(() async {
    await repository.close();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(safetyApp(repository, child: const EmergencyContactsScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the saved contacts with their keys', (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    expect(find.byKey(const ValueKey<String>(EmergencyContactsScreen.screenKey)), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey<String>('emergency-contact-$i')), findsOneWidget);
    }
    expect(find.text('منى أحمد'), findsOneWidget);
  });

  testWidgets('an empty list shows the empty state', (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    expect(find.byKey(const ValueKey<String>('emergency-contacts-empty')), findsOneWidget);
    expect(find.text('لا توجد جهات اتصال'), findsOneWidget);
  });

  testWidgets('the add button is disabled once three contacts exist',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    final AppButton button =
        tester.widget<AppButton>(find.byKey(const ValueKey<String>('emergency-add-contact')));
    expect(button.onPressed, isNull);
    expect(find.text('اكتمل العدد (3 جهات)'), findsOneWidget);
  });

  testWidgets('a valid contact is added and saved', (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-add-contact')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(nameKey), 'هدى');
    await tester.enterText(find.byKey(phoneKey), '01055555555');
    await tester.enterText(find.byKey(relationKey), 'الأخت');
    await tester.tap(find.byKey(saveKey));
    await tester.pumpAndSettle();

    expect(find.text('هدى'), findsOneWidget);
    expect(repository.saved.single.contacts.single.phone, '01055555555');
  });

  testWidgets('an invalid phone keeps the editor open with an Arabic error',
      (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-add-contact')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(nameKey), 'هدى');
    await tester.enterText(find.byKey(phoneKey), '12345');
    await tester.tap(find.byKey(saveKey));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('emergency-contact-error')), findsOneWidget);
    expect(find.text('الرقم لازم يكون 11 رقمًا'), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  testWidgets('an empty name is refused', (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-add-contact')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(phoneKey), '01055555555');
    await tester.tap(find.byKey(saveKey));
    await tester.pumpAndSettle();

    expect(find.text('أدخل اسمًا (3 أحرف على الأقل)'), findsOneWidget);
  });

  testWidgets('cancelling the editor changes nothing', (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-add-contact')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(nameKey), 'ملغاة');
    await tester.tap(find.byKey(cancelKey));
    await tester.pumpAndSettle();

    expect(find.text('ملغاة'), findsNothing);
    expect(repository.saved, isEmpty);
  });

  testWidgets('a contact is edited in place', (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-contact-0')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(nameKey), 'منى م.');
    await tester.tap(find.byKey(saveKey));
    await tester.pumpAndSettle();

    expect(find.text('منى م.'), findsOneWidget);
    expect(repository.saved.last.contacts.first.name, 'منى م.');
  });

  testWidgets('deleting asks for confirmation and removes the contact',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-contact-delete-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('خالد محمود'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-confirm-delete')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('emergency-contact-2')), findsNothing);
    expect(repository.saved.last.contacts.length, 2);
  });

  testWidgets('cancelling the delete keeps every contact', (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-contact-delete-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('emergency-cancel-delete')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('emergency-contact-2')), findsOneWidget);
    expect(repository.saved, isEmpty);
  });

  testWidgets('the phone field is left-to-right', (WidgetTester tester) async {
    useTallScreen(tester);
    repository = FakeSafetyRepository();
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('emergency-add-contact')));
    await tester.pumpAndSettle();

    final EditableText phone = tester.widget<EditableText>(
      find.descendant(of: find.byKey(phoneKey), matching: find.byType(EditableText)),
    );
    expect(phone.textDirection, TextDirection.ltr);
  });

  testWidgets('the screen explains what the contacts are for',
      (WidgetTester tester) async {
    useTallScreen(tester);
    await open(tester);

    expect(find.textContaining('يتم إبلاغ جهات الاتصال'), findsOneWidget);
    expect(find.textContaining('رقم مصري من 11 رقمًا'), findsOneWidget);
  });

  test('the model caps the list at three', () {
    expect(SafetySettings.maxContacts, 3);
  });
}
