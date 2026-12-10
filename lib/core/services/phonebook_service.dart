import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart';

/// One contact picked from (or typed into) the phonebook.
class PhonebookContact {
  const PhonebookContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Reads the device phonebook behind an explicit permission request.
///
/// `flutter_contacts` answers a plain `bool`, so a permanent refusal is
/// indistinguishable from a first refusal — the picker sheet therefore offers
/// both «إعادة المحاولة» and «فتح الإعدادات».
class PhonebookService {
  const PhonebookService();

  Future<bool> requestPermission() => FlutterContacts.requestPermission();

  Future<bool> openSettings() => Geolocator.openAppSettings();

  /// Contacts that actually carry a phone number, sorted by name.
  Future<List<PhonebookContact>> loadContacts() async {
    final List<Contact> contacts = await FlutterContacts.getContacts(withProperties: true);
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
    out.sort((PhonebookContact a, PhonebookContact b) => a.name.compareTo(b.name));
    return out;
  }

  /// Rewrites +20… / 0020… / 1xxxxxxxxx into the `01xxxxxxxxx` form the rest of
  /// the app validates, and leaves anything else untouched.
  static String normalizeEgyptian(String raw) {
    final String digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0020')) return '0${digits.substring(4)}';
    if (digits.startsWith('20') && digits.length >= 12) return '0${digits.substring(2)}';
    if (digits.length == 10 && digits.startsWith('1')) return '0$digits';
    return digits.isEmpty ? raw.trim() : digits;
  }
}
