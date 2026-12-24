import 'phonebook_service_stub.dart'
    if (dart.library.io) 'phonebook_service_io.dart'
    if (dart.library.js_interop) 'phonebook_service_web.dart' as platform;
import 'phonebook_types.dart';
import '../../core/utils/formatters.dart';

export 'phonebook_types.dart';

/// Reads the device phonebook behind an explicit permission request.
///
/// Native (Android / iOS) reads the whole phonebook through `flutter_contacts`
/// and lists it in a searchable sheet. Web uses the browser Contact Picker API
/// (`navigator.contacts.select`), which opens the phone's own contact list and
/// returns one contact. When the browser has no Contact Picker, [isSupported]
/// is `false` and the picker shows a clear manual-entry message instead of a
/// dead permission dialog.
class PhonebookService {
  const PhonebookService();

  /// `false` only when the platform cannot open a phonebook at all.
  bool get isSupported => platform.phonebookSupported();

  /// `true` when [loadContacts] lists every contact (native), `false` when the
  /// browser picker returns only the one contact the rider chose.
  bool get listsAllContacts => platform.phonebookListsAll();

  Future<bool> requestPermission() => platform.requestPhonebookPermission();

  Future<bool> openSettings() => platform.openPhonebookSettings();

  Future<List<PhonebookContact>> loadContacts() =>
      platform.loadPhonebookContacts();

  /// Rewrites +20… / 0020… / 1xxxxxxxxx into the `01xxxxxxxxx` form the rest of
  /// the app validates, and leaves anything else untouched.
  static String normalizeEgyptian(String raw) {
    final String digits = Digits.only(raw);
    if (digits.startsWith('0020')) return '0${digits.substring(4)}';
    if (digits.startsWith('20') && digits.length >= 12) {
      return '0${digits.substring(2)}';
    }
    if (digits.length == 10 && digits.startsWith('1')) return '0$digits';
    return digits.isEmpty ? raw.trim() : digits;
  }
}
