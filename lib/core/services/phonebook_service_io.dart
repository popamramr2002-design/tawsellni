import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart';

import '../observability/app_logger.dart';
import 'phonebook_types.dart';

/// Native (Android / iOS): the whole phonebook is read behind READ_CONTACTS.
bool phonebookSupported() => true;

bool phonebookListsAll() => true;

Future<bool> requestPhonebookPermission() async {
  try {
    return await FlutterContacts.requestPermission(readonly: true);
  } catch (error, stack) {
    // The plugin answered with an error, not with a refusal. Answering `false`
    // here is what made the picker tell the rider she refused contacts and send
    // her to Settings for a permission she may already have granted.
    AppLogger.instance.error('phonebook_permission_failed', error: error, stack: stack);
    throw const PhonebookUnavailable();
  }
}

Future<bool> openPhonebookSettings() async {
  try {
    return await Geolocator.openAppSettings();
  } catch (error, stack) {
    // `false` means "there was no settings screen to open", which the picker
    // handles by re-checking instead of waiting. Worth a line in the log.
    AppLogger.instance.error('phonebook_settings_failed', error: error, stack: stack);
    return false;
  }
}

/// Contacts that actually carry a phone number, sorted by name.
Future<List<PhonebookContact>> loadPhonebookContacts() async {
  final List<Contact> contacts =
      await FlutterContacts.getContacts(withProperties: true);
  final List<PhonebookContact> out = <PhonebookContact>[];
  for (final Contact contact in contacts) {
    final String name = contact.displayName.trim();
    if (name.isEmpty) continue;
    final List<String> numbers = contact.phones
        .map((Phone phone) => phone.number.trim())
        .where((String number) => number.isNotEmpty)
        .toList(growable: false);
    if (numbers.isEmpty) continue;
    out.add(PhonebookContact(name: name, phone: numbers.first));
  }
  out.sort(
    (PhonebookContact a, PhonebookContact b) => a.name.compareTo(b.name),
  );
  return out;
}
