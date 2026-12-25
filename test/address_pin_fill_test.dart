import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/profile/presentation/widgets/address_form_sheet.dart';

/// The pin has to fill the fields he is otherwise typing at a door.
///
/// He reported it twice: drop the pin, and the street still has to be written by
/// hand. Two causes, both here — the readable label the map already carries was
/// ignored in favour of a geocoder that answers nothing on his phone, and the
/// fields were only written when area *and* street were both empty.
void main() {
  test('a building number comes off the front of the label', () {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('12 شارع 9، المعادي');
    expect(parts.building, '12');
    expect(parts.street, 'شارع 9');
    expect(parts.area, 'المعادي');
  });

  test('a label with no number still fills street and area', () {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('شارع 9، المعادي، الجيزة');
    expect(parts.building, isNull);
    expect(parts.street, 'شارع 9');
    expect(parts.area, 'المعادي');
  });

  test('one part only: the street, and the governorate covers the area', () {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom('شارع 9', governorateName: 'الجيزة');
    expect(parts.street, 'شارع 9');
    expect(parts.area, 'الجيزة');
  });

  test('an empty label fills nothing', () {
    final ({String street, String area, String? building}) parts = addressPartsFrom('');
    expect(parts.street, isEmpty);
    expect(parts.building, isNull);
  });
}
