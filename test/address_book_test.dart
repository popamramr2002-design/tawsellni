import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/profile/data/address_book_store.dart';
import 'package:tawsellni/features/profile/domain/entities/contact_phone.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';

/// The address book's rules, without a store, a network or a widget: three
/// addresses at most, exactly one default, a default that survives a delete, and
/// the Egyptian field rules the checkout depends on.
DeliveryAddress _address({
  required String id,
  String label = 'البيت',
  String building = '12',
  String floor = '3',
  String apartment = '5',
  bool isDefault = false,
}) =>
    DeliveryAddress(
      id: id,
      label: label,
      area: 'المعادي',
      street: 'شارع 9',
      building: building,
      floor: floor,
      apartment: apartment,
      landmark: 'جنب الصيدلية',
      phone: '01012345678',
      isDefault: isDefault,
    );

void main() {
  group('address rules', () {
    test('the first address saved becomes the default', () {
      final List<DeliveryAddress> book =
          AddressBookRules.upsert(const <DeliveryAddress>[], _address(id: 'a'));
      expect(book, hasLength(1));
      expect(book.single.isDefault, isTrue);
    });

    test('a third address is allowed and a fourth is refused', () {
      List<DeliveryAddress> book = const <DeliveryAddress>[];
      for (final String id in <String>['a', 'b', 'c']) {
        book =
            AddressBookRules.upsert(book, _address(id: id, label: 'عنوان $id'));
      }
      expect(book, hasLength(DeliveryAddress.maxAddresses));
      final List<DeliveryAddress> refused =
          AddressBookRules.upsert(book, _address(id: 'd', label: 'رابع'));
      expect(refused, hasLength(3));
      expect(refused.any((DeliveryAddress a) => a.id == 'd'), isFalse);
    });

    test('editing an address at the limit is not a new row', () {
      List<DeliveryAddress> book = const <DeliveryAddress>[];
      for (final String id in <String>['a', 'b', 'c']) {
        book =
            AddressBookRules.upsert(book, _address(id: id, label: 'عنوان $id'));
      }
      final List<DeliveryAddress> edited = AddressBookRules.upsert(
        book,
        _address(id: 'b', label: 'عنوان b', building: '14'),
      );
      expect(edited, hasLength(3));
      expect(
          edited.firstWhere((DeliveryAddress a) => a.id == 'b').building, '14');
    });

    test('exactly one default survives a second default being set', () {
      List<DeliveryAddress> book = const <DeliveryAddress>[];
      for (final String id in <String>['a', 'b']) {
        book =
            AddressBookRules.upsert(book, _address(id: id, label: 'عنوان $id'));
      }
      book = AddressBookRules.makeDefault(book, 'b');
      expect(book.where((DeliveryAddress a) => a.isDefault).length, 1);
      expect(book.firstWhere((DeliveryAddress a) => a.isDefault).id, 'b');
    });

    test('deleting the default promotes the first remaining address', () {
      List<DeliveryAddress> book = const <DeliveryAddress>[];
      for (final String id in <String>['a', 'b']) {
        book =
            AddressBookRules.upsert(book, _address(id: id, label: 'عنوان $id'));
      }
      book = AddressBookRules.remove(book, 'a');
      expect(book, hasLength(1));
      expect(book.single.id, 'b');
      expect(book.single.isDefault, isTrue);
    });

    test('deleting the last address leaves an empty book, not a broken default',
        () {
      List<DeliveryAddress> book =
          AddressBookRules.upsert(const <DeliveryAddress>[], _address(id: 'a'));
      book = AddressBookRules.remove(book, 'a');
      expect(book, isEmpty);
      expect(AddressBookRules.defaultOf(book), isNull);
    });

    test('an unknown id changes nothing', () {
      final List<DeliveryAddress> book =
          AddressBookRules.upsert(const <DeliveryAddress>[], _address(id: 'a'));
      expect(AddressBookRules.remove(book, 'nope'), same(book));
      expect(AddressBookRules.makeDefault(book, 'nope'), same(book));
    });
  });

  group('field rules', () {
    test('a building number is required and must carry a digit', () {
      expect(DeliveryAddress.validateBuilding(''), isNotNull);
      expect(DeliveryAddress.validateBuilding('عمارة'), isNotNull);
      expect(DeliveryAddress.validateBuilding('12'), isNull);
      expect(DeliveryAddress.validateBuilding('12أ'), isNull);
      expect(DeliveryAddress.validateBuilding('12/3'), isNull);
    });

    test('a floor can be ground, a number, or a number with a letter', () {
      expect(DeliveryAddress.validateFloor('أرضي'), isNull);
      expect(DeliveryAddress.validateFloor('3'), isNull);
      expect(DeliveryAddress.validateFloor('3أ'), isNull);
      expect(DeliveryAddress.validateFloor(''), isNull, reason: 'optional');
      expect(DeliveryAddress.validateFloor('الدور التالت'), isNotNull);
    });

    test('an apartment can carry one letter', () {
      expect(DeliveryAddress.validateApartment('12'), isNull);
      expect(DeliveryAddress.validateApartment('12أ'), isNull);
      expect(DeliveryAddress.validateApartment('12AB'), isNotNull);
    });

    test('the label is required: it is what the checkout list shows', () {
      expect(DeliveryAddress.validateLabel('   '), isNotNull);
      expect(DeliveryAddress.validateLabel('بيت ماما'), isNull);
    });

    test('an Egyptian mobile is 11 digits starting 01x', () {
      expect(DeliveryAddress.validatePhone('01012345678'), isNull);
      expect(DeliveryAddress.validatePhone('01112345678'), isNull);
      expect(DeliveryAddress.validatePhone('0201234567'), isNotNull);
      expect(DeliveryAddress.validatePhone('0101234567'), isNotNull);
    });

    test('the readable line never prints coordinates', () {
      const DeliveryAddress address = DeliveryAddress(
        id: 'a',
        label: 'البيت',
        area: 'المعادي',
        street: 'شارع 9',
        building: '12',
        floor: '3',
        apartment: '5',
        landmark: 'جنب الصيدلية',
        lat: 30.0211,
        lng: 31.2025,
      );
      expect(address.oneLine.contains('30.0211'), isFalse);
      expect(address.oneLine.contains('31.2025'), isFalse);
      expect(address.oneLine.contains('12'), isTrue);
      expect(address.oneLine.contains('أرضي'), isFalse);
    });
  });

  group('contact numbers', () {
    test('spaces and dashes do not let a duplicate through', () {
      expect(ContactPhone.normalise('010 1234 5678'), '01012345678');
      expect(ContactPhone.normalise('010-1234-5678'), '01012345678');
    });

    test('a number is validated with the same rule as the address form', () {
      expect(ContactPhone.validateNumber('01012345678'), isNull);
      expect(ContactPhone.validateNumber('12345'), isNotNull);
    });
  });
}
