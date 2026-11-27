import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/features/safety/data/demo_safety_repository.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';

/// Phase A — Step 4: demo mode keeps the preferences on the device, so closing
/// and reopening the app shows the same choice (tech_debt.md DEBT-006).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DemoSafetyRepository.resetForTests();
  });

  test('a fresh demo user starts with three trusted contacts', () async {
    final DemoSafetyRepository repo = DemoSafetyRepository(
      userId: 'u1',
      latency: Duration.zero,
    );
    final SafetySettings settings = await repo.load();

    expect(settings.contacts.length, 3);
    expect(settings.isOn(SafetyToggle.requireRidePin), isTrue);
  });

  test('a saved toggle is still there for a brand new instance', () async {
    final DemoSafetyRepository first = DemoSafetyRepository(userId: 'u2', latency: Duration.zero);
    final SafetySettings loaded = await first.load();
    await first.save(loaded.withToggle(SafetyToggle.recordAudio, true));

    // Simulates closing and reopening the app: process cache cleared.
    DemoSafetyRepository.resetForTests();

    final SafetySettings reopened = await DemoSafetyRepository(
      userId: 'u2',
      latency: Duration.zero,
    ).load();

    expect(reopened.isOn(SafetyToggle.recordAudio), isTrue);
  });

  test('contacts survive a restart too', () async {
    final DemoSafetyRepository repo = DemoSafetyRepository(userId: 'u3', latency: Duration.zero);
    final SafetySettings loaded = await repo.load();
    await repo.save(
      loaded.copyWith(
        contacts: const <EmergencyContact>[
          EmergencyContact(name: 'هدى', phone: '01055555555', relation: 'الأخت'),
        ],
      ),
    );

    DemoSafetyRepository.resetForTests();

    final SafetySettings reopened =
        await DemoSafetyRepository(userId: 'u3', latency: Duration.zero).load();
    expect(reopened.contacts.single.name, 'هدى');
  });

  test('two users never see each other settings', () async {
    final DemoSafetyRepository a = DemoSafetyRepository(userId: 'a', latency: Duration.zero);
    final DemoSafetyRepository b = DemoSafetyRepository(userId: 'b', latency: Duration.zero);

    await a.save((await a.load()).withToggle(SafetyToggle.hidePhoneNumber, true));

    expect((await a.load()).isOn(SafetyToggle.hidePhoneNumber), isTrue);
    expect((await b.load()).isOn(SafetyToggle.hidePhoneNumber), isFalse);
  });

  test('watch emits the loaded document and then every save', () async {
    final DemoSafetyRepository repo = DemoSafetyRepository(userId: 'u4', latency: Duration.zero);
    final List<SafetySettings> seen = <SafetySettings>[];

    final StreamSubscription<SafetySettings> subscription = repo.watch().listen(seen.add);
    await Future<void>.delayed(Duration.zero);

    await repo.save((await repo.load()).withToggle(SafetyToggle.shareEta, false));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(seen.length, greaterThanOrEqualTo(2));
    expect(seen.last.isOn(SafetyToggle.shareEta), isFalse);
    await subscription.cancel();
  });
}
