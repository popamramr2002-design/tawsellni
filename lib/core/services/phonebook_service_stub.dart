import 'phonebook_types.dart';

bool phonebookSupported() => false;

bool phonebookListsAll() => false;

Future<bool> requestPhonebookPermission() async => false;

Future<bool> openPhonebookSettings() async => false;

Future<List<PhonebookContact>> loadPhonebookContacts() async =>
    throw const PhonebookUnavailable();
