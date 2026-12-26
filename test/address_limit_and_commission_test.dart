import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/settings/address_rules.dart';
import 'package:tawsellni/core/settings/app_settings.dart';
import 'package:tawsellni/features/profile/data/address_book_store.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';

/// The two numbers that used to be written in code and now come from the panel.
///
/// Both are the kind of value that quietly disagrees with the operator: a
/// commission the app assumes and the database does not hold, and an address
/// limit a rider hits at a number nobody chose. The tests pin the shipped
/// fallbacks (what a device that has never reached the panel does) and the
/// behaviour of the panel's value once it arrives.
DeliveryAddress _address(String id) => DeliveryAddress(
      id: id,
      label: 'عنوان $id',
      area: 'المعادي',
      street: 'شارع 9',
      building: '12',
      phone: '01012345678',
    );

void main() {
  group('the kitchen commission', () {
    test('ships at 5, which is the agreed rate', () {
      expect(const AppSettings().commissionFood, 5);
    });
  });

  group('the address limit', () {
    tearDown(AddressRules.reset);

    test('ships at 3 so a device that never read the panel behaves as before', () {
      AddressRules.reset();
      expect(AddressRules.maxSaved, 3);
      expect(DeliveryAddress.maxAddresses, 3);
    });

    test('follows the panel, and the address book refuses the row after it', () {
      AddressRules.apply(7);
      expect(DeliveryAddress.maxAddresses, 7);

      List<DeliveryAddress> book = const <DeliveryAddress>[];
      for (int i = 0; i < 7; i++) {
        book = AddressBookRules.upsert(book, _address('a$i'));
      }
      expect(book, hasLength(7));

      final List<DeliveryAddress> refused =
          AddressBookRules.upsert(book, _address('eighth'));
      expect(refused, hasLength(7), reason: 'the eighth address must be refused');
    });

    test('a panel value outside 1..20 is clamped, not obeyed', () {
      AddressRules.apply(0);
      expect(AddressRules.maxSaved, 1);
      AddressRules.apply(99);
      expect(AddressRules.maxSaved, 20);
    });

    test('an unusable value keeps the number we already have', () {
      AddressRules.apply(4);
      AddressRules.apply(null);
      AddressRules.apply('');
      AddressRules.apply('كذا');
      expect(AddressRules.maxSaved, 4);
    });
  });
}
