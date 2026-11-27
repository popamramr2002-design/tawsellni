import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/safety/data/safety_settings.dart';

import 'safety_test_doubles.dart';

/// Phase A — Step 4: the safety model, its defaults and its snapshot.
void main() {
  group('defaults', () {
    test('there are twelve toggles, eleven of them user-facing', () {
      expect(SafetyToggle.values.length, 12);
      expect(SafetyToggle.visible.length, 11);
      expect(
        SafetyToggle.values.where((SafetyToggle t) => t.section == SafetySection.automatic).length,
        1,
      );
    });

    test('the sections split 6 / 3 / 2', () {
      int count(SafetySection section) =>
          SafetyToggle.visible.where((SafetyToggle t) => t.section == section).length;
      expect(count(SafetySection.personal), 6);
      expect(count(SafetySection.sharing), 3);
      expect(count(SafetySection.emergency), 2);
    });

    test('the defaults mirror the SQL defaults of migration 0024', () {
      final SafetySettings settings = SafetySettings.defaults();
      expect(settings.isOn(SafetyToggle.shareTripLink), isTrue);
      expect(settings.isOn(SafetyToggle.shareLiveLocation), isTrue);
      expect(settings.isOn(SafetyToggle.notifyTrustedContacts), isTrue);
      expect(settings.isOn(SafetyToggle.requireRidePin), isTrue);
      expect(settings.isOn(SafetyToggle.nightSafetyChecks), isTrue);
      expect(settings.isOn(SafetyToggle.shareEta), isTrue);
      expect(settings.isOn(SafetyToggle.sosOnRouteDeviation), isTrue);
      expect(settings.isOn(SafetyToggle.autoCallEmergency), isFalse);
      expect(settings.isOn(SafetyToggle.hidePhoneNumber), isFalse);
      expect(settings.isOn(SafetyToggle.recordAudio), isFalse);
      expect(settings.isOn(SafetyToggle.verifiedCaptainsOnly), isFalse);
      expect(settings.enabledCount, 7);
      expect(settings.visibleEnabledCount, 6);
      expect(settings.contacts, isEmpty);
    });

    test('the db column names match the migration', () {
      expect(
        SafetyToggle.values.map((SafetyToggle t) => t.dbColumn).toList(),
        <String>[
          'share_trip_link',
          'share_live_location',
          'notify_trusted_contacts',
          'auto_call_emergency',
          'hide_phone_number',
          'require_ride_pin',
          'record_audio',
          'night_safety_checks',
          'verified_captains_only',
          'female_driver_only',
          'share_eta',
          'sos_on_route_deviation',
        ],
      );
      expect(SafetyToggle.fromColumn('require_ride_pin'), SafetyToggle.requireRidePin);
      expect(SafetyToggle.fromColumn('nope'), isNull);
    });
  });

  group('copyWith / equality', () {
    test('withToggle flips one switch and keeps the rest', () {
      final SafetySettings base = SafetySettings.defaults();
      final SafetySettings next = base.withToggle(SafetyToggle.recordAudio, true);
      expect(next.isOn(SafetyToggle.recordAudio), isTrue);
      expect(base.isOn(SafetyToggle.recordAudio), isFalse);
      expect(next.enabledCount, base.enabledCount + 1);
    });

    test('equal documents compare equal and hash the same', () {
      final SafetySettings a = SafetySettings.defaults();
      final SafetySettings b = SafetySettings.defaults();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(a.withToggle(SafetyToggle.hidePhoneNumber, true)));
    });

    test('clearUpdatedAt drops the timestamp', () {
      final SafetySettings stamped = SafetySettings.defaults().copyWith(updatedAt: DateTime(2026));
      expect(stamped.copyWith(clearUpdatedAt: true).updatedAt, isNull);
    });
  });

  group('json', () {
    test('toJson writes one key per column plus the contacts', () {
      final Map<String, dynamic> json = settingsWithContacts().toJson();
      expect(json.length, 13); // 12 columns + contacts (no updated_at on a fresh doc)
      for (final SafetyToggle toggle in SafetyToggle.values) {
        expect(json.containsKey(toggle.dbColumn), isTrue, reason: toggle.dbColumn);
      }
      expect((json['emergency_contacts'] as List<dynamic>).length, 3);
    });

    test('a full round trip keeps every value', () {
      final SafetySettings original = settingsWithContacts()
          .withToggle(SafetyToggle.recordAudio, true)
          .copyWith(updatedAt: DateTime.utc(2026, 11, 21, 10));
      expect(SafetySettings.fromJson(original.toJson()), original);
    });

    test('a missing column keeps its default instead of throwing', () {
      final SafetySettings parsed = SafetySettings.fromJson(const <String, dynamic>{
        'record_audio': true,
      });
      expect(parsed.isOn(SafetyToggle.recordAudio), isTrue);
      expect(parsed.isOn(SafetyToggle.requireRidePin), isTrue);
      expect(parsed.isOn(SafetyToggle.autoCallEmergency), isFalse);
    });

    test('malformed contacts are dropped and the list is capped at three', () {
      final SafetySettings parsed = SafetySettings.fromJson(const <String, dynamic>{
        'emergency_contacts': <dynamic>[
          <String, dynamic>{'name': '', 'phone': '01012345678'},
          <String, dynamic>{'name': 'أ', 'phone': ''},
          <String, dynamic>{'name': 'ب', 'phone': '01111111111'},
          <String, dynamic>{'name': 'ج', 'phone': '01222222222'},
          <String, dynamic>{'name': 'د', 'phone': '01333333333'},
          <String, dynamic>{'name': 'ه', 'phone': '01444444444'},
        ],
      });
      expect(parsed.contacts.length, 3);
      expect(parsed.contacts.first.name, 'ب');
    });

    test('a non-map contacts value is ignored', () {
      expect(
        SafetySettings.fromJson(const <String, dynamic>{'emergency_contacts': 'oops'}).contacts,
        isEmpty,
      );
    });
  });

  group('snapshot', () {
    test('the snapshot freezes both counts and the capture time', () {
      final Map<String, dynamic> snapshot = settingsWithContacts().getSnapshot();
      expect(snapshot['enabled_count'], 7);
      expect(snapshot['visible_enabled_count'], 6);
      expect(snapshot['contact_count'], 3);
      expect(DateTime.tryParse(snapshot['captured_at'] as String), isNotNull);
      expect(snapshot['require_ride_pin'], isTrue);
    });
  });

  group('phone validation', () {
    test('accepts a valid Egyptian mobile', () {
      expect(egyptianPhoneError('01012345678'), isNull);
      expect(egyptianPhoneError('011 9876 5432'), isNull);
    });

    test('rejects a wrong length', () {
      expect(egyptianPhoneError('0101234'), isNotNull);
      expect(egyptianPhoneError('010123456789'), isNotNull);
    });

    test('rejects a number that does not start with 01, and empty input', () {
      expect(egyptianPhoneError('0212345678'), isNotNull);
      expect(egyptianPhoneError(''), isNotNull);
    });
  });
}
