import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/features/captain/domain/commission.dart';
import 'package:tawsellni/features/rider_orders/data/orders_repository.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/offer_and_trip.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/ride_request.dart';
import 'package:tawsellni/features/rider_orders/domain/entities/service_type.dart';
import 'package:tawsellni/features/wallet/domain/entities/wallet_models.dart';

/// End-to-end journey against the demo backend that mirrors the Supabase schema:
/// request → captain offer → accept → arrive → start → deliver → rate → commission.
/// The same transitions are enforced server-side by the SQL functions in
/// supabase/migrations/0003_business_logic.sql.
void main() {
  late OrdersRepository repository;

  setUp(() {
    repository = OrdersRepository(client: null, demo: true, userId: DemoStore.riderId);
  });

  test('full rider journey completes and charges commission', () async {
    const ServiceType service = ServiceType(
      id: 'inside_city',
      code: 'inside_city',
      name: 'داخل المدينة',
      icon: 'location_city',
      baseFare: 12,
      perKm: 6.5,
      perMin: 1,
      minFare: 25,
    );

    final RideRequest request = await repository.createRequest(
      service: service,
      pickup: const GeoPoint(lat: 30.0501, lng: 31.2412, address: 'العتبة'),
      dropoff: const GeoPoint(lat: 30.0626, lng: 31.2497, address: 'وسط البلد'),
      distanceKm: 4.2,
      durationMin: 14,
      suggestedPrice: 55,
      riderPrice: 60,
      notes: 'شنطة كبيرة',
    );

    expect(request.status, RequestStatus.searching);
    expect(request.offeredPrice, 60);

    // Two captains bid; the rider accepts the first one.
    DemoStore.instance.addDemoOffer(request.id, 1);
    DemoStore.instance.addDemoOffer(request.id, 2);
    final int offers =
        DemoStore.instance.offers.where((DriverOffer o) => o.requestId == request.id).length;
    expect(offers, 2);

    final String winningOffer =
        DemoStore.instance.offers.firstWhere((DriverOffer o) => o.requestId == request.id).id;
    final Trip trip = await repository.acceptOffer(winningOffer);
    expect(trip.status, TripStatus.arriving);

    final RideRequest accepted =
        DemoStore.instance.requests.firstWhere((RideRequest r) => r.id == request.id);
    expect(accepted.status, RequestStatus.accepted);

    // Accepting one offer rejects the rest.
    final Iterable<DriverOffer> others = DemoStore.instance.offers
        .where((DriverOffer o) => o.requestId == request.id && o.id != winningOffer);
    expect(others.every((DriverOffer o) => o.status == OfferStatus.rejected), isTrue);

    // Trip progression.
    await repository.confirmReceipt(trip.id);
    final Trip delivered = DemoStore.instance.trips.firstWhere((Trip t) => t.id == trip.id);
    expect(delivered.isFinished, isTrue);

    // Rating is mandatory and does not change the fare.
    await repository.rateTrip(tripId: trip.id, stars: 5, comment: 'كابتن محترم');
    final Trip rated = DemoStore.instance.trips.firstWhere((Trip t) => t.id == trip.id);
    expect(rated.riderRated, isTrue);
    expect(rated.finalPrice, trip.finalPrice);

    // Commission follows the level discount and is booked as a wallet transaction.
    final CommissionBreakdown breakdown = const CommissionCalculator()
        .breakdown(price: rated.finalPrice, level: DemoStore.instance.captain.level);
    expect(breakdown.commission, greaterThan(0));
    expect(
      DemoStore.instance.transactions.any((WalletTransaction tx) => tx.type == WalletTransactionType.commission),
      isTrue,
    );
  });

  test('cancel_request closes the request and rejects pending offers', () async {
    const ServiceType parcel = ServiceType(
      id: 'parcel',
      code: 'parcel',
      name: 'طرود',
      icon: 'inventory_2',
      baseFare: 15,
      perKm: 7,
      perMin: 0.8,
      minFare: 30,
    );
    final RideRequest request = await repository.createRequest(
      service: parcel,
      pickup: const GeoPoint(lat: 30.05, lng: 31.24, address: 'أ'),
      dropoff: const GeoPoint(lat: 30.06, lng: 31.25, address: 'ب'),
      distanceKm: 2,
      durationMin: 8,
      suggestedPrice: 32,
      riderPrice: 35,
    );
    DemoStore.instance.addDemoOffer(request.id, 1);
    await repository.cancelRequest(request.id, 'غيّرت رأيي');

    final RideRequest cancelled =
        DemoStore.instance.requests.firstWhere((RideRequest r) => r.id == request.id);
    expect(cancelled.status, RequestStatus.cancelled);
    expect(
      DemoStore.instance.offers
          .where((DriverOffer o) => o.requestId == request.id)
          .every((DriverOffer o) => o.status != OfferStatus.pending),
      isTrue,
    );
  });
}
