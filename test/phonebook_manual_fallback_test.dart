import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/services/phonebook_service.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/core/widgets/phonebook_picker.dart';

class _FakePhonebookService implements PhonebookService {
  _FakePhonebookService({
    this.isSupported = false,
    this.listsAllContacts = false,
    this.loadError,
  });

  @override
  final bool isSupported;
  @override
  final bool listsAllContacts;
  final Object? loadError;
  int loadCalls = 0;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> openSettings() async => false;

  @override
  Future<List<PhonebookContact>> loadContacts() async {
    loadCalls++;
    final Object? error = loadError;
    if (error != null) throw error;
    return const <PhonebookContact>[];
  }
}

Future<BuildContext> _pumpHost(WidgetTester tester) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Builder(
            builder: (BuildContext context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  return captured;
}

void main() {
  testWidgets('unsupported platform opens the manual entry dialog without '
      'reading the phonebook', (WidgetTester tester) async {
    final BuildContext context = await _pumpHost(tester);
    final _FakePhonebookService service = _FakePhonebookService();

    final Future<PhonebookContact?> result =
        showPhonebookPicker(context, service: service);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('phonebook-manual-dialog')),
        findsOneWidget);
    expect(service.loadCalls, 0);

    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-name')),
      'أحمد علي',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-phone')),
      '+20 100 123 4567',
    );
    await tester.tap(find.byKey(const ValueKey<String>('phonebook-manual-save')));
    await tester.pumpAndSettle();

    final PhonebookContact? contact = await result;
    expect(contact, isNotNull);
    expect(contact!.name, 'أحمد علي');
    expect(contact.phone, '01001234567');
    expect(find.byKey(const ValueKey<String>('phonebook-manual-dialog')),
        findsNothing);
  });

  testWidgets('an empty name falls back to the phone number',
      (WidgetTester tester) async {
    final BuildContext context = await _pumpHost(tester);
    final Future<PhonebookContact?> result = showPhonebookPicker(
      context,
      service: _FakePhonebookService(),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-phone')),
      '01001234567',
    );
    await tester.tap(find.byKey(const ValueKey<String>('phonebook-manual-save')));
    await tester.pumpAndSettle();

    final PhonebookContact? contact = await result;
    expect(contact, isNotNull);
    expect(contact!.name, '01001234567');
    expect(contact.phone, '01001234567');
  });

  testWidgets('an empty phone keeps the dialog open until cancelled',
      (WidgetTester tester) async {
    final BuildContext context = await _pumpHost(tester);
    final Future<PhonebookContact?> result = showPhonebookPicker(
      context,
      service: _FakePhonebookService(),
    );
    await tester.pumpAndSettle();

    bool done = false;
    unawaited(result.then((_) => done = true));

    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-name')),
      'منى',
    );
    await tester.tap(find.byKey(const ValueKey<String>('phonebook-manual-save')));
    await tester.pump();

    expect(done, isFalse);
    expect(find.byKey(const ValueKey<String>('phonebook-manual-dialog')),
        findsOneWidget);

    await tester.tap(
        find.byKey(const ValueKey<String>('phonebook-manual-cancel')));
    await tester.pumpAndSettle();

    expect(await result, isNull);
    expect(find.byKey(const ValueKey<String>('phonebook-manual-dialog')),
        findsNothing);
  });

  testWidgets('a browser picker that throws PhonebookUnavailable falls back '
      'to manual entry', (WidgetTester tester) async {
    final BuildContext context = await _pumpHost(tester);
    final _FakePhonebookService service = _FakePhonebookService(
      isSupported: true,
      listsAllContacts: false,
      loadError: const PhonebookUnavailable(),
    );

    final Future<PhonebookContact?> result =
        showPhonebookPicker(context, service: service);
    await tester.pumpAndSettle();

    expect(service.loadCalls, 1);
    expect(find.byKey(const ValueKey<String>('phonebook-manual-dialog')),
        findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-name')),
      'سارة',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('phonebook-manual-phone')),
      '00201012345678',
    );
    await tester.tap(find.byKey(const ValueKey<String>('phonebook-manual-save')));
    await tester.pumpAndSettle();

    final PhonebookContact? contact = await result;
    expect(contact, isNotNull);
    expect(contact!.name, 'سارة');
    expect(contact.phone, '01012345678');
  });
}
