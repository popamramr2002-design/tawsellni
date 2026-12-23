import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';
import 'package:tawsellni/features/profile/data/address_book_store.dart';
import 'package:tawsellni/features/profile/domain/entities/delivery_address.dart';

/// A kitchen order must carry the same address a grocery order does: the
/// written line with the building, floor, apartment and landmark, the contact
/// number the driver calls, and the map pin — not a label and a sentence.
class SeededBook extends AddressBookController {
  SeededBook(List<DeliveryAddress> seed) : super(userId: null) {
    state = seed;
  }
}

const DeliveryAddress _home = DeliveryAddress(
  id: 'a-home',
  label: 'البيت',
  area: 'المعادي',
  street: 'شارع 9',
  building: '12',
  floor: '3',
  apartment: '5أ',
  landmark: 'جنب صيدلية النور',
  lat: 30.0211,
  lng: 31.2025,
  formattedAddress: 'شارع 9، المعادي، القاهرة',
  phone: '01012345678',
  isDefault: true,
);

void main() {
  test('the kitchen address carries the pin, the number and the written line',
      () {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        addressBookProvider
            .overrideWith((Ref ref) => SeededBook(<DeliveryAddress>[_home])),
      ],
    );
    addTearDown(container.dispose);

    final List<KitchenAddress> addresses =
        container.read(kitchenAddressesProvider);
    expect(addresses, hasLength(1));
    final KitchenAddress address = addresses.single;

    expect(address.phone, '01012345678');
    expect(address.lat, 30.0211);
    expect(address.lng, 31.2025);

    // The line the cook and the driver read.
    expect(address.details, contains('12'));
    expect(address.details, contains('شارع 9'));
    expect(address.details, contains('الدور 3'));
    expect(address.details, contains('شقة 5أ'));
    expect(address.details, contains('علامة مميزة'));
    expect(address.details.contains('30.0211'), isFalse);

    // The JSONB the order writes: the same keys a grocery order writes.
    final Map<String, dynamic> map = address.toMap();
    expect(map['phone'], '01012345678');
    expect(map['lat'], 30.0211);
    expect(map['lng'], 31.2025);
    expect(map['details'], address.details);
    expect(map['is_default'], isTrue);
  });

  test('an order address read back keeps its number and pin', () {
    const KitchenAddress original = KitchenAddress(
      id: 'a-home',
      label: 'البيت',
      details: '12 شارع 9، المعادي',
      phone: '01012345678',
      lat: 30.0211,
      lng: 31.2025,
      isDefault: true,
    );
    final KitchenAddress round = KitchenAddress.fromMap(original.toMap());
    expect(round.phone, original.phone);
    expect(round.lat, original.lat);
    expect(round.lng, original.lng);
    expect(round.details, original.details);
  });

  test('choosing a number at checkout writes it onto the order address only',
      () {
    final KitchenAddress address = const KitchenAddress(
      id: 'a-home',
      label: 'البيت',
      details: '12 شارع 9',
      phone: '01000000000',
    ).copyWith(phone: '01111111111');

    expect(address.phone, '01111111111');
    // The pin and the written line are untouched by a number change.
    expect(address.details, '12 شارع 9');
  });
}
