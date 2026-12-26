import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One saved-address list, read from one place.
///
/// A rider with a saved address opened «من فين؟» and was told they had none: the
/// picker read `savedAddressesProvider`, a local-only list that nothing has
/// written since the address book moved to `AddressBookController` and
/// `public.user_addresses`. The screen now reads `addressBookProvider`; this
/// guard stops the next screen from reaching for the retired store and quietly
/// showing an empty list again.
///
/// The retired file keeps its own definition — nothing calls it.
void main() {
  test('no screen reads the retired saved-addresses store', () {
    final List<String> offenders = <String>[];

    for (final FileSystemEntity entity
        in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('saved_addresses_store.dart')) continue;

      if (entity.readAsStringSync().contains('savedAddressesProvider(')) {
        offenders.add(entity.path);
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'the address book is `addressBookProvider`; a screen that reads the '
          'retired local store shows a rider with saved addresses an empty list',
    );
  });
}
