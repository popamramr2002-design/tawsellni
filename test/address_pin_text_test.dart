import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/profile/presentation/widgets/address_form_sheet.dart';

/// The pin must contribute an address or nothing — never a sentence about a map.
///
/// The live defect: «تحديد الموقع على الخريطة» → a real point in Giza →
/// «تأكيد الموقع» → the street field filled with «موقع على الخريطة», because the
/// picker answers that sentence when it has no name for the point and the form
/// treated any non-empty label as an address. The customer then had to type the
/// area and the building on top of a pin that contributed four words.
void main() {
  test('the picker sentence is not an address', () {
    expect(readableAddressOrNull(null), isNull);
    expect(readableAddressOrNull(''), isNull);
    expect(readableAddressOrNull('   '), isNull);
    expect(readableAddressOrNull('موقع على الخريطة'), isNull);
    expect(readableAddressOrNull('  موقع على الخريطة  '), isNull);
  });

  test('a real label is passed through untouched', () {
    const String label = '12 شارع السودان، فيصل، الجيزة، مصر';
    expect(readableAddressOrNull(label), label);
  });

  test('a geocoder line fills the building, the street and the area', () {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('12 شارع السودان، فيصل، الجيزة، مصر');
    expect(parts.building, '12');
    expect(parts.street, contains('شارع السودان'));
    expect(parts.area, 'فيصل');
  });

  test('a house number on its own line does not become the street', () {
    // Nominatim writes «12، شارع السودان، فيصل، الجيزة» as often as «12 شارع
    // السودان، فيصل»; the first used to leave the street as «12» and the area as
    // the street's name.
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('12، شارع السودان، فيصل، الجيزة');
    expect(parts.building, '12');
    expect(parts.street, contains('شارع السودان'));
    expect(parts.area, 'فيصل');
  });

  test('a line without a house number still fills the street', () {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('شارع السودان، فيصل');
    expect(parts.building, isNull);
    expect(parts.street, contains('شارع السودان'));
    expect(parts.area, 'فيصل');
  });
}
