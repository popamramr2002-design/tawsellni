import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';
import 'package:tawsellni/features/safety/providers/safety_providers.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 4: optimistic toggles, the 500 ms debounce and the rollback.
void main() {
  late FakeSafetyRepository repository;
  late ProviderContainer container;

  ProviderContainer create() {
    final ProviderContainer c = ProviderContainer(
      overrides: <Override>[safetyRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    repository = FakeSafetyRepository();
    container = create();
  });

  tearDown(() async {
    await repository.close();
  });

  Future<SafetySettings> awaitSettings(ProviderContainer c) async {
    await c.read(safetySettingsProvider.future);
    return c.read(safetyControllerProvider);
  }

  test('the controller starts from the repository document', () async {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
    container = create();

    final SafetySettings settings = await awaitSettings(container);
    expect(settings.contacts.length, 3);
    expect(settings.isOn(SafetyToggle.requireRidePin), isTrue);
  });

  test('a toggle changes the state before the write happens', () async {
    await awaitSettings(container);

    container.read(safetyControllerProvider.notifier).toggle(SafetyToggle.recordAudio);

    expect(container.read(safetyControllerProvider).isOn(SafetyToggle.recordAudio), isTrue);
    expect(repository.saved, isEmpty);
  });

  test('the write waits for the debounce window', () async {
    await awaitSettings(container);

    container.read(safetyControllerProvider.notifier).toggle(SafetyToggle.recordAudio);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(repository.saved, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(repository.saved.length, 1);
    expect(repository.saved.single.isOn(SafetyToggle.recordAudio), isTrue);
  });

  test('two quick toggles collapse into one write', () async {
    await awaitSettings(container);
    final SafetyController controller = container.read(safetyControllerProvider.notifier);

    controller.toggle(SafetyToggle.recordAudio);
    controller.toggle(SafetyToggle.hidePhoneNumber);
    await Future<void>.delayed(const Duration(milliseconds: 700));

    expect(repository.saved.length, 1);
    final SafetySettings written = repository.saved.single;
    expect(written.isOn(SafetyToggle.recordAudio), isTrue);
    expect(written.isOn(SafetyToggle.hidePhoneNumber), isTrue);
  });

  test('a failed write rolls back and reports an Arabic message', () async {
    repository.failSave = true;
    await awaitSettings(container);

    container.read(safetyControllerProvider.notifier).toggle(SafetyToggle.recordAudio);
    await Future<void>.delayed(const Duration(milliseconds: 700));

    expect(container.read(safetyControllerProvider).isOn(SafetyToggle.recordAudio), isFalse);
    expect(container.read(safetySaveErrorProvider), contains('لم يتم حفظ'));
    expect(container.read(safetySavingProvider), isFalse);
  });

  test('saveNow flushes immediately and clears the error', () async {
    await awaitSettings(container);

    container.read(safetyControllerProvider.notifier).toggle(SafetyToggle.recordAudio);
    await container.read(safetyControllerProvider.notifier).saveNow();

    expect(repository.saved.length, 1);
    expect(container.read(safetySaveErrorProvider), isNull);
  });

  test('a valid contact is appended and saved', () async {
    await awaitSettings(container);
    final SafetyController controller = container.read(safetyControllerProvider.notifier);

    final bool ok = controller.addContact(
      const EmergencyContact(name: 'هدى', phone: '01055555555', relation: 'الأخت'),
    );
    await controller.saveNow();

    expect(ok, isTrue);
    expect(container.read(safetyControllerProvider).contacts.length, 1);
    expect(repository.saved.single.contacts.single.name, 'هدى');
  });

  test('an invalid phone is refused without touching the state', () async {
    await awaitSettings(container);
    final SafetyController controller = container.read(safetyControllerProvider.notifier);

    final bool ok = controller.addContact(const EmergencyContact(name: 'هدى', phone: '123'));

    expect(ok, isFalse);
    expect(container.read(safetyControllerProvider).contacts, isEmpty);
    expect(container.read(safetySaveErrorProvider), contains('11'));
  });

  test('a fourth contact is refused with the contacts-full message', () async {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
    container = create();
    await awaitSettings(container);

    final bool ok = container.read(safetyControllerProvider.notifier).addContact(
          const EmergencyContact(name: 'رابعة', phone: '01055555555'),
        );

    expect(ok, isFalse);
    expect(container.read(safetySaveErrorProvider), contains('3'));
  });

  test('contacts can be edited and removed', () async {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
    container = create();
    await awaitSettings(container);
    final SafetyController controller = container.read(safetyControllerProvider.notifier);

    expect(
      controller.updateContact(0, const EmergencyContact(name: 'منى م.', phone: '01012345678')),
      isTrue,
    );
    expect(container.read(safetyControllerProvider).contacts.first.name, 'منى م.');

    expect(controller.removeContact(1), isTrue);
    expect(container.read(safetyControllerProvider).contacts.length, 2);
    expect(controller.removeContact(9), isFalse);
  });

  test('reset restores every default and saves at once', () async {
    repository = FakeSafetyRepository(initial: settingsWithContacts());
    container = create();
    await awaitSettings(container);

    await container.read(safetyControllerProvider.notifier).reset();

    final SafetySettings reset = container.read(safetyControllerProvider);
    expect(reset.contacts, isEmpty);
    expect(reset.enabledCount, 7);
    expect(repository.saved.single.contacts, isEmpty);
  });
}
