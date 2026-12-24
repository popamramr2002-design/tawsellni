import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';

/// The captain's kitchen-delivery screen is only reachable if the trip knows the
/// order is a kitchen order. It does, through `requests.variant` — the field
/// `dispatch_kitchen_order_internal` writes when it turns a kitchen order into a
/// delivery — which the trip read already embeds under `request`.
///
/// These tests pin the mapping, because the button hangs off it and a silent
/// `null` here is a screen the captain can never open.
void main() {
  Map<String, dynamic> trip({String? variant}) => <String, dynamic>{
        'id': 'trip-1',
        'request_id': 'req-1',
        'captain_id': 'cap-1',
        'status': 'accepted',
        'request': <String, dynamic>{
          'id': 'req-1',
          'variant': variant,
          'pickup_address': 'فيصل، شارع الملك فيصل',
          'drop_address': 'الهرم، شارع ترسا',
          'service_type': <String, dynamic>{'name': 'توصيل أكل بيتي'},
        },
      };

  test('a kitchen delivery is recognised from the request variant', () {
    final Trip kitchen = Trip.fromMap(trip(variant: 'kitchen'));
    expect(kitchen.isKitchenDelivery, isTrue);
    expect(kitchen.variant, 'kitchen');
    // The same read still carries the addresses the trip screen draws.
    expect(kitchen.pickupAddress, 'فيصل، شارع الملك فيصل');
    expect(kitchen.dropAddress, 'الهرم، شارع ترسا');
  });

  test('a ride is not a kitchen delivery, and neither is a missing variant', () {
    expect(Trip.fromMap(trip(variant: 'ride')).isKitchenDelivery, isFalse);
    expect(Trip.fromMap(trip(variant: 'parcel')).isKitchenDelivery, isFalse);
    // An older payload with no `request` at all must not throw and must not
    // claim to be a kitchen delivery.
    expect(Trip.fromMap(trip()).isKitchenDelivery, isFalse);
    expect(
      Trip.fromMap(<String, dynamic>{'id': 't', 'request_id': 'r', 'captain_id': 'c'})
          .isKitchenDelivery,
      isFalse,
    );
  });
}
