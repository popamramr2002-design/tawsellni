import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/request_kind.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';

RideRequest _request({
  String serviceTypeId = 'intra',
  String? variant,
  GeoPoint? dropoff,
}) =>
    RideRequest(
      id: 'r1',
      riderId: 'u1',
      serviceTypeId: serviceTypeId,
      pickup: const GeoPoint(lat: 30.01, lng: 31.20, address: 'المطبخ'),
      dropoff: dropoff,
      variant: variant,
      createdAt: DateTime(2026, 12, 25),
    );

void main() {
  group('the request type decides the card', () {
    test('a kitchen dispatch is a kitchen order, whatever its service', () {
      expect(_request(serviceTypeId: 'intra', variant: 'kitchen').kind, RequestKind.kitchen);
      // The variant outranks the service: dispatch writes it on the row it makes.
      expect(_request(serviceTypeId: 'freight', variant: 'kitchen').kind, RequestKind.kitchen);
    });

    test('the goods services are shipments', () {
      for (final String service in <String>['freight', 'parcel', 'market', 'pickup']) {
        expect(_request(serviceTypeId: service).kind, RequestKind.shipment, reason: service);
      }
    });

    test('everything else is a ride', () {
      for (final String service in <String>['intra', 'intercity', 'scooter', 'premium']) {
        expect(_request(serviceTypeId: service).kind, RequestKind.ride, reason: service);
      }
    });

    test('a fare, a price and cash are three different words', () async {
      // The words live in the ARB now: the enum carries the key and the screen
      // translates it, because a domain enum has no `BuildContext`.
      final AppLocalizations l10n = await AppLocalizations.delegate.load(const Locale('ar'));
      expect(RequestKind.ride.priceLabel(l10n), 'سعر الراكب');
      expect(RequestKind.shipment.priceLabel(l10n), 'سعر الشحنة');
      expect(RequestKind.kitchen.priceLabel(l10n), 'المبلغ اللي هتحصّله');
      // Three different keys, not three spellings of one.
      expect(<String>{
        RequestKind.ride.priceLabelKey,
        RequestKind.shipment.priceLabelKey,
        RequestKind.kitchen.priceLabelKey,
      }.length, 3);
    });
  });

  group('a destination with no point is not a destination', () {
    test('no dropoff at all', () {
      expect(_request().hasDropoffPin, isFalse);
    });

    test('an address carried as text with zero coordinates', () {
      final RideRequest r = _request(
        dropoff: const GeoPoint(lat: 0, lng: 0, address: '12 شارع السودان'),
      );
      expect(r.hasDropoffPin, isFalse);
    });

    test('a real pin', () {
      final RideRequest r = _request(
        dropoff: const GeoPoint(lat: 30.02, lng: 31.21, address: '12 شارع السودان'),
      );
      expect(r.hasDropoffPin, isTrue);
    });
  });
}
