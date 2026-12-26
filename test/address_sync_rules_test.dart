import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/profile/data/address_book_store.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';

/// The two rules that decide whether an address reaches the account.
///
/// Both were found by watching what `public.user_addresses` actually answers:
/// a floor typed «٣» passed the app's own validation and then failed the table's
/// `user_addresses_floor_shape` check, and a second «البيت» failed
/// `user_addresses_label_unique`. Both errors were swallowed by a bare catch, so
/// the address stayed on the device and looked saved.
DeliveryAddress _address({
  required String id,
  String label = 'البيت',
  String building = '12',
  String floor = '3',
  String apartment = '5',
}) =>
    DeliveryAddress(
      id: id,
      label: label,
      area: 'فيصل',
      street: 'شارع الملك فيصل',
      building: building,
      floor: floor,
      apartment: apartment,
      phone: '01012345678',
    );

void main() {
  group('a duplicate label is refused before the upload', () {
    final List<DeliveryAddress> book = <DeliveryAddress>[_address(id: 'a')];

    test('the same label is taken', () {
      expect(AddressBookRules.labelTaken(book, 'البيت'), isTrue);
    });

    test('case and surrounding spaces do not make it a different label', () {
      expect(AddressBookRules.labelTaken(book, '  البيت  '), isTrue);
      expect(AddressBookRules.labelTaken(<DeliveryAddress>[_address(id: 'b', label: 'Work')], ' work '),
          isTrue);
    });

    test('editing the row that holds the label is allowed', () {
      expect(AddressBookRules.labelTaken(book, 'البيت', exceptId: 'a'), isFalse);
    });

    test('another label is free', () {
      expect(AddressBookRules.labelTaken(book, 'الشغل'), isFalse);
    });
  });

  group('the row the app sends is the row the table accepts', () {
    test('Arabic-Indic digits become ASCII in the payload', () {
      final Map<String, dynamic> row =
          _address(id: 'a', building: '١٢', floor: '٣', apartment: '٥').toMap();

      expect(row['building'], '12');
      expect(row['floor'], '3');
      expect(row['apartment'], '5');
    });

    test('a floor with a letter keeps the letter', () {
      final Map<String, dynamic> row =
          _address(id: 'a', floor: '٣أ').toMap();

      expect(row['floor'], '3أ');
    });
  });
}
