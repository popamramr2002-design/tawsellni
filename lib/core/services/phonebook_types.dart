/// One contact picked from (or typed into) the phonebook.
class PhonebookContact {
  const PhonebookContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Thrown when the device or browser cannot open the phonebook at all.
class PhonebookUnavailable implements Exception {
  const PhonebookUnavailable();
}
