import 'package:flutter_contacts/flutter_contacts.dart';

/// A simplified contact entry used by the phonebook picker.
class PhonebookContact {
  const PhonebookContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Reads device contacts and normalizes Egyptian mobile numbers.
class PhonebookService {
  const PhonebookService();

  Future<bool> hasPermission() async {
    final PermissionStatus status =
        await FlutterContacts.permissions.check(PermissionType.read);
    return status == PermissionStatus.granted ||
        status == PermissionStatus.limited;
  }

  Future<PermissionStatus> checkPermission() async {
    return FlutterContacts.permissions.check(PermissionType.read);
  }

  Future<PermissionStatus> requestPermission() async {
    return FlutterContacts.permissions.request(PermissionType.read);
  }

  Future<void> openSettings() async {
    await FlutterContacts.permissions.openSettings();
  }

  Future<List<PhonebookContact>> loadContacts() async {
    final List<Contact> contacts = await FlutterContacts.getAll(
      properties: <ContactProperty>{ContactProperty.name, ContactProperty.phone},
    );
    final List<PhonebookContact> result = <PhonebookContact>[];
    for (final Contact contact in contacts) {
      final String name = (contact.displayName ?? '').trim();
      for (final Phone phone in contact.phones) {
        final String normalized = normalizeEgyptian(phone.number);
        if (normalized.isEmpty) continue;
        result.add(
          PhonebookContact(
            name: name.isEmpty ? normalized : name,
            phone: normalized,
          ),
        );
      }
    }
    return result;
  }

  /// Normalizes an Egyptian mobile number to 11 digits starting with 01.
  /// Returns the original trimmed value when it cannot be normalized.
  static String normalizeEgyptian(String raw) {
    String digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('0020')) {
      digits = '0${digits.substring(4)}';
    } else if (digits.startsWith('20') && digits.length == 12) {
      digits = '0${digits.substring(2)}';
    }
    if (digits.length != 11 || !digits.startsWith('01')) {
      return raw.trim();
    }
    return digits;
  }
}
