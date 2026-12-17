import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart';

import 'phonebook_types.dart';

/// Native (Android / iOS): the whole phonebook is read behind READ_CONTACTS.
bool phonebookSupported() => true;

bool phonebookListsAll() => true;

Future<bool> requestPhonebookPermission() async {
  try {
    return await FlutterContacts.requestPermission(readonly: true);
  } catch (_) {
    return false;
  }
}

Future<bool> openPhonebookSettings() async {
  try {
    return await Geolocator.openAppSettings();
  } catch (_) {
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
