import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'phonebook_types.dart';

/// The browser Contact Picker API (`navigator.contacts.select`), available on
/// Chrome for Android over HTTPS. Returns `null` when the browser lacks it.
JSObject? _contactsManager() {
  final JSAny? navigator = globalContext.getProperty<JSAny?>('navigator'.toJS);
  if (navigator == null || !navigator.isA<JSObject>()) return null;
  final JSObject nav = navigator as JSObject;
  if (!nav.has('contacts')) return null;
  final JSAny? contacts = nav.getProperty<JSAny?>('contacts'.toJS);
  if (contacts == null || !contacts.isA<JSObject>()) return null;
  final JSObject manager = contacts as JSObject;
  return manager.has('select') ? manager : null;
}

bool phonebookSupported() => _contactsManager() != null;

/// The browser picker asks for permission itself and returns one contact.
bool phonebookListsAll() => false;

Future<bool> requestPhonebookPermission() async => phonebookSupported();

Future<bool> openPhonebookSettings() async => false;

/// Opens the browser's native contact picker. An empty list means the rider
/// closed the picker without choosing a contact.
Future<List<PhonebookContact>> loadPhonebookContacts() async {
  final JSObject? manager = _contactsManager();
  if (manager == null) throw const PhonebookUnavailable();
  final JSArray<JSString> properties = <JSString>['name'.toJS, 'tel'.toJS].toJS;
  final JSObject options =
      <String, Object?>{'multiple': false}.jsify()! as JSObject;
  final JSPromise<JSArray<JSObject>> promise = manager.callMethod<
      JSPromise<JSArray<JSObject>>>(
    'select'.toJS,
    properties,
    options,
  );
  final JSArray<JSObject> picked = await promise.toDart;
  final List<PhonebookContact> out = <PhonebookContact>[];
  for (final JSObject item in picked.toDart) {
    final Object? nameRaw = item.getProperty<JSAny?>('name'.toJS).dartify();
    final Object? telRaw = item.getProperty<JSAny?>('tel'.toJS).dartify();
    final String name = nameRaw is List
        ? nameRaw.whereType<String>().join(' ').trim()
        : '';
    final String phone = telRaw is List && telRaw.isNotEmpty
        ? '${telRaw.first}'.trim()
        : '';
    if (phone.isEmpty) continue;
    out.add(PhonebookContact(name: name.isEmpty ? phone : name, phone: phone));
  }
  return out;
}
